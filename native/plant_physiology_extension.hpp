#pragma once
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

// Batch arithmetic over ForestTrees' detached arrays. Soil/Fungi remain owners
// of exchanged elements; callbacks occur in original stable-ID order.
class ForestPlantPhysiologyNative : public RefCounted {
    GDCLASS(ForestPlantPhysiologyNative, RefCounted);
    static constexpr double day_s = 86400.0, year_s = 365.0 * day_s;
    struct Trait {
        double crown, transpiration, flood, stress_days, recovery_days, lifespan, lethal;
        double minimum_light, maximum_height, reference_height, height_growth, carbon, cn, cp, mature;
        double flowering, seed_cost, leaf_on, leaf_off, minimum_saturation;
        bool annual, biennial, ecto, fruit, insect, ripe;
    };
    static bool traits(const Array &input, std::vector<Trait> &out) {
        for (int s=0;s<input.size();++s) {
            if(input[s].get_type()!=Variant::DICTIONARY) return false;
            const Dictionary d=input[s]; Trait t;
#define TRAIT(member,key) if(!d.has(key))return false; t.member=double(d[key]); if(!std::isfinite(t.member))return false
            TRAIT(crown,"crown_radius_m"); TRAIT(transpiration,"transpiration_m_s");
            TRAIT(flood,"flood_depth_m"); TRAIT(stress_days,"stress_days"); TRAIT(recovery_days,"recovery_days");
            TRAIT(lifespan,"lifespan_years"); TRAIT(lethal,"lethal_stress"); TRAIT(minimum_light,"minimum_light");
            TRAIT(maximum_height,"max_height_m"); TRAIT(reference_height,"reference_height_m");
            TRAIT(height_growth,"height_growth_m_year"); TRAIT(carbon,"biomass_kg_c");
            TRAIT(cn,"cn_ratio"); TRAIT(cp,"cp_ratio"); TRAIT(mature,"mature_age_years");
            TRAIT(flowering,"flowering"); TRAIT(seed_cost,"seed_cost_kg_c"); TRAIT(leaf_on,"leaf_on_day"); TRAIT(leaf_off,"leaf_off_day");
#undef TRAIT
            if(t.crown<0 || t.transpiration<0 || t.flood<=0 || t.stress_days<=0 || t.recovery_days<=0 ||
                t.lifespan<=0 || t.minimum_light>=1 || t.reference_height<=0 || t.maximum_height<=0 ||
                t.carbon<=0 || t.cn<=0 || t.cp<=0 || t.seed_cost<=0) return false;
            t.minimum_saturation=d.get("minimum_soil_saturation",0.0);
            if(!std::isfinite(t.minimum_saturation)||t.minimum_saturation<0||t.minimum_saturation>1)return false;
            t.annual=d.get("annual",false); t.biennial=d.get("biennial",false);
            t.ecto=d.get("ecto",false); t.fruit=d.get("fruit_bearing",false);
            t.insect=d.get("insect_pollinated",false); t.ripe=d.get("ripe",false);
            out.push_back(t);
        }
        return true;
    }
    static bool floats(const Dictionary &d,const char *key,int64_t n,PackedFloat64Array &a) {
        if(!d.has(key)||d[key].get_type()!=Variant::PACKED_FLOAT64_ARRAY) return false;
        a=d[key]; if(a.size()!=n)return false;
        for(double v:a)if(!std::isfinite(v))return false;
        return true;
    }
    static bool identity(const Dictionary &state,int traits_n,PackedInt32Array &species,PackedByteArray &alive) {
        if(!state.has("species")||!state.has("alive") ||
            state["species"].get_type()!=Variant::PACKED_INT32_ARRAY ||
            state["alive"].get_type()!=Variant::PACKED_BYTE_ARRAY) return false;
        species=state["species"]; alive=state["alive"];
        if(alive.size()!=species.size())return false;
        for(int64_t i=0;i<species.size();++i)
            if(species[i]<0 || species[i]>=traits_n || alive[i]>1)return false;
        return true;
    }
    static bool roots(const Dictionary &state,int64_t n,int64_t cells,PackedInt32Array &root) {
        if(!state.has("root_cells") || state["root_cells"].get_type()!=Variant::PACKED_INT32_ARRAY)return false;
        root=state["root_cells"];if(root.size()!=n)return false;
        for(int c:root)if(c<0||c>=cells)return false;
        return true;
    }
    static double lerp(double a,double b,double w) {return a+(b-a)*w;}
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("seed_decay","state","traits","context"), &ForestPlantPhysiologyNative::seed_decay);
        ClassDB::bind_method(D_METHOD("finish_seeds","seeds","reserved","fruit","count"), &ForestPlantPhysiologyNative::finish_seeds);
        ClassDB::bind_method(D_METHOD("forcing","positions","evaporation","growth","extent"), &ForestPlantPhysiologyNative::forcing);
        ClassDB::bind_method(D_METHOD("transpiration","state","traits","context"), &ForestPlantPhysiologyNative::transpiration);
        ClassDB::bind_method(D_METHOD("growth","state","traits","context"), &ForestPlantPhysiologyNative::growth);
        ClassDB::bind_method(D_METHOD("assimilate","state","traits","context","trade","refund","pollination"), &ForestPlantPhysiologyNative::assimilate);
    }
public:
    Dictionary seed_decay(const Dictionary &state,const Array &definitions,const Dictionary &ctx) const {
        std::vector<Trait> ts;PackedInt32Array sp;PackedByteArray alive;
        if(!traits(definitions,ts)||!identity(state,ts.size(),sp,alive))return {};
        const int64_t total=sp.size(),count=ctx.get("count",-1);
        const double dt=ctx.get("dt",-1.0),extent=ctx.get("extent",0.0),day=ctx.get("day",0.0),growth=ctx.get("growth",0.0);
        if(count<0||count>total||!std::isfinite(dt)||dt<=0||!std::isfinite(extent)||extent<=.02||!std::isfinite(day)||!std::isfinite(growth))return {};
        PackedFloat64Array sc,sn,np,reserved,sizes,yaw,dc;
        if(!floats(state,"seed_c",total,sc)||!floats(state,"seed_n",total,sn)||!floats(state,"seed_p",total,np)||
            !floats(state,"reserved_seed_c",total,reserved)||!floats(state,"size",total,sizes)||
            !floats(state,"yaw",total,yaw)||!floats(state,"dead_c",total,dc))return {};
        if(!state.has("positions")||state["positions"].get_type()!=Variant::PACKED_VECTOR3_ARRAY||
            !state.has("fallen")||state["fallen"].get_type()!=Variant::PACKED_BYTE_ARRAY)return {};
        const PackedVector3Array points=state["positions"];const PackedByteArray fallen=state["fallen"];
        if(points.size()!=total||fallen.size()!=total)return {};
        for(auto p:points)if(!p.is_finite())return {};
        const bool collect=ctx.get("collect_litter",false);
        double lc=state.get("litter_kg_c",0.0),ln=state.get("litter_kg_n",0.0),lp=state.get("litter_kg_p",0.0);
        if(!std::isfinite(lc)||!std::isfinite(ln)||!std::isfinite(lp))return {};
        PackedVector3Array deposits;PackedFloat64Array c_deposits,n_deposits,p_deposits;
        PackedInt32Array mothers,logs;Dictionary occupancy;
        for(int64_t i=0;i<count;++i) {
            if(fallen[i]&&dc[i]>.01)logs.append(i);
            if(alive[i])occupancy[Vector2i(int(double(points[i].x)/2),int(double(points[i].z)/2))]=true;
        }
        const double fraction=1.0-std::exp(-.5*dt/year_s);
        auto *c=sc.ptrw(),*n=sn.ptrw(),*p=np.ptrw();
        for(int64_t i=0;i<count;++i) {
            const auto &t=ts[sp[i]];
            const double decayed=std::max(0.0,c[i]-reserved[i])*fraction;
            const double dn=decayed/t.cn,dp=decayed/t.cp;
            c[i]-=decayed;n[i]-=dn;p[i]-=dp;
            if(decayed!=0 || dn!=0 || dp!=0) {
                if(collect) {
                    Vector3 end=points[i];
                    if(fallen[i]) {
                        const double length=sizes[i]*t.reference_height*.8;
                        end+=Vector3(std::cos(yaw[i]),0,std::sin(yaw[i]))*real_t(length);
                        end.x=std::clamp(double(end.x),.01,extent-.01);
                        end.z=std::clamp(double(end.z),.01,extent-.01);
                    }
                    for(int j=0;j<3;++j) {
                        deposits.append(points[i].lerp(end,real_t(j/2.0)));
                        c_deposits.append(decayed/3);n_deposits.append(dn/3);p_deposits.append(dp/3);
                    }
                }
                lc+=decayed;ln+=dn;lp+=dp;
            }
            if(t.annual && (day<t.leaf_on || day>=t.leaf_off))continue;
            if(growth>0 && c[i]-reserved[i]>=t.seed_cost)mothers.append(i);
        }
        Dictionary out;out["seed_c"]=sc;out["seed_n"]=sn;out["seed_p"]=np;
        out["litter_kg_c"]=lc;out["litter_kg_n"]=ln;out["litter_kg_p"]=lp;
        out["mothers"]=mothers;out["logs"]=logs;out["occupancy"]=occupancy;
        out["deposit_positions"]=deposits;out["deposit_c"]=c_deposits;out["deposit_n"]=n_deposits;out["deposit_p"]=p_deposits;return out;
    }
    PackedFloat64Array finish_seeds(const PackedFloat64Array &seeds,const PackedFloat64Array &reserved,
            const PackedFloat64Array &fruit,int64_t count) const {
        if(count<0||count>fruit.size()||seeds.size()!=fruit.size()||reserved.size()!=fruit.size())return {};
        for(int64_t i=0;i<count;++i)if(!std::isfinite(seeds[i])||!std::isfinite(reserved[i])||!std::isfinite(fruit[i]))return {};
        PackedFloat64Array out=fruit;auto *p=out.ptrw();
        for(int64_t i=0;i<count;++i)p[i]=std::min(p[i],std::max(0.0,seeds[i]-reserved[i]));
        return out;
    }
    Dictionary forcing(const PackedVector3Array &positions,const PackedFloat64Array &evap,
            const PackedFloat64Array &growth,double extent) const {
        const int side=int(std::round(std::sqrt(evap.size())));
        if(side<=0 || side*side!=evap.size() || growth.size()!=evap.size() || !std::isfinite(extent)||extent<=0)return {};
        for(double v:evap)if(!std::isfinite(v))return {};
        for(double v:growth)if(!std::isfinite(v))return {};
        for(auto p:positions)if(!p.is_finite())return {};
        PackedFloat64Array e,g;e.resize(positions.size());g.resize(positions.size());
        auto *ep=e.ptrw(),*gp=g.ptrw();
        for(int64_t i=0;i<positions.size();++i) {
            const auto pos=positions[i];
            // Same float32 Vector2 geometry, then float64 interpolation as GDScript.
            const Vector2 p=(Vector2(pos.x,pos.z)/real_t(extent)).clamp(Vector2(),Vector2(1,1))*side-Vector2(.5,.5);
            const int x=int(std::floor(p.x)),z=int(std::floor(p.y));
            const int a=std::clamp(z,0,side-1)*side,b=std::clamp(z+1,0,side-1)*side;
            const int l=std::clamp(x,0,side-1),r=std::clamp(x+1,0,side-1);
            const double wx=double(p.x)-x,wz=double(p.y)-z;
            ep[i]=lerp(lerp(evap[a+l],evap[a+r],wx),lerp(evap[b+l],evap[b+r],wx),wz);
            gp[i]=lerp(lerp(growth[a+l],growth[a+r],wx),lerp(growth[b+l],growth[b+r],wx),wz);
        }
        Dictionary out;out["evaporation"]=e;out["growth"]=g;return out;
    }
    PackedFloat64Array transpiration(const Dictionary &state,const Array &definitions,const Dictionary &ctx) const {
        std::vector<Trait> ts;PackedInt32Array sp,root;PackedByteArray alive;
        const int64_t cells=ctx.get("cells",0);const double dt=ctx.get("water_dt",-1.0),area=ctx.get("cell_area",0.0);
        if(!traits(definitions,ts)||!identity(state,ts.size(),sp,alive)||cells<=0||cells>4194304||
            !std::isfinite(dt)||dt<0||!std::isfinite(area)||area<=0||!roots(state,sp.size(),cells,root))return {};
        PackedFloat64Array sizes,evap,leaves;
        if(!floats(state,"size",sp.size(),sizes)||!floats(ctx,"local_evaporation",sp.size(),evap)||!floats(ctx,"leaves",ts.size(),leaves))return {};
        PackedFloat64Array demand;demand.resize(cells);auto *out=demand.ptrw();
        volatile double exponent=2.0;
        constexpr double pi=3.14159265358979323846;
        for(int64_t i=0;i<sp.size();++i)if(alive[i]) {
            const auto &t=ts[sp[i]];
            const double crown_area=pi*std::pow(t.crown*sizes[i],exponent);
            out[root[i]]+=t.transpiration*leaves[sp[i]]*evap[i]*crown_area*dt/area;
        }
        return demand;
    }
    Dictionary growth(const Dictionary &state,const Array &definitions,const Dictionary &ctx) const {
        std::vector<Trait> ts;PackedInt32Array sp,root;PackedByteArray alive;
        if(!traits(definitions,ts)||!identity(state,ts.size(),sp,alive))return {};
        const auto n=sp.size();
        const double dt=ctx.get("dt",-1.0),wdt=ctx.get("water_dt",-1.0);
        if(!std::isfinite(dt)||dt<=0||!std::isfinite(wdt)||wdt<0)return {};
        PackedFloat64Array supplied,demand,depth,leaves,evap,local_growth,saturation;
        if(!ctx.has("demand")||ctx["demand"].get_type()!=Variant::PACKED_FLOAT64_ARRAY)return {};
        demand=ctx["demand"];const auto cells=demand.size();
        if(!floats(ctx,"demand",cells,demand)||!floats(ctx,"supplied",cells,supplied)||!floats(ctx,"depth",cells,depth)||
            !roots(state,n,cells,root)||!floats(ctx,"leaves",ts.size(),leaves)||!floats(ctx,"local_evaporation",n,evap)||
            !floats(ctx,"local_growth",n,local_growth))return {};
        if(ctx.has("saturation")) {if(!floats(ctx,"saturation",cells,saturation))return {};}
        else {saturation.resize(cells);saturation.fill(1.0);}
        if(!ctx.has("seasonal_death")||ctx["seasonal_death"].get_type()!=Variant::PACKED_BYTE_ARRAY)return {};
        PackedByteArray seasonal=ctx["seasonal_death"];if(seasonal.size()!=int64_t(ts.size()))return {};
#define FLOAT_INPUT(name) PackedFloat64Array name;if(!floats(state,#name,n,name))return {}
        FLOAT_INPUT(size);FLOAT_INPUT(last_supply);FLOAT_INPUT(stress);FLOAT_INPUT(age_years);FLOAT_INPUT(light);FLOAT_INPUT(biomass_c);
#undef FLOAT_INPUT
        auto *supply_out=last_supply.ptrw(),*stress_out=stress.ptrw(),*age_out=age_years.ptrw();
        PackedFloat64Array gc,nn,np;gc.resize(n);nn.resize(n);np.resize(n);
        auto *c_out=gc.ptrw(),*n_out=nn.ptrw(),*p_out=np.ptrw();PackedInt32Array dead;
        volatile double exponent=3.0;
        for(int64_t i=0;i<n;++i)if(alive[i]) {
            const int s=sp[i],k=root[i];const auto &t=ts[s];
            double ratio=demand[k]>0?std::clamp(supplied[k]/demand[k],0.0,1.0):1.0;
            if(wdt==0 && t.transpiration*leaves[s]*evap[i]>0)ratio=supply_out[i];
            supply_out[i]=ratio;
            const double flood=std::clamp(depth[k]/t.flood-1.0,0.0,1.0);
            const double habitat=t.minimum_saturation>0?std::clamp(1.0-saturation[k]/t.minimum_saturation,0.0,1.0):0.0;
            const double target=std::max(std::max(1.0-ratio,flood),habitat);
            const double days=target>stress_out[i]?t.stress_days:t.recovery_days;
            stress_out[i]=target+(stress_out[i]-target)*std::exp(-dt/(days*day_s));
            age_out[i]+=dt/year_s;
            const double lifespan=std::min(t.lifespan,t.annual?1.0:(t.biennial?2.0:t.lifespan));
            if(stress_out[i]>=t.lethal || age_out[i]>=lifespan || seasonal[s]){dead.append(i);continue;}
            double growing=local_growth[i]*leaves[s];
            growing*=ratio*(1.0-stress_out[i])*std::clamp((light[i]-t.minimum_light)/(1.0-t.minimum_light),0.0,1.0);
            const double ceiling=t.maximum_height/t.reference_height;
            const double next=std::min(ceiling,size[i]+t.height_growth/t.reference_height*growing*dt/year_s*std::max(0.0,1-size[i]/ceiling));
            c_out[i]=std::max(0.0,t.carbon*std::pow(next,exponent)-biomass_c[i]);
            n_out[i]=c_out[i]/t.cn;p_out[i]=c_out[i]/t.cp;
        }
        Dictionary out;out["last_supply"]=last_supply;out["stress"]=stress;out["age_years"]=age_years;
        out["growth_c"]=gc;out["nitrogen"]=nn;out["phosphorus"]=np;out["deaths"]=dead;return out;
    }
    Dictionary assimilate(const Dictionary &state,const Array &definitions,const Dictionary &ctx,
            const Callable &trade,const Callable &refund,const Callable &pollination) const {
        std::vector<Trait> ts;PackedInt32Array sp;PackedByteArray alive;
        if(!traits(definitions,ts)||!identity(state,ts.size(),sp,alive))return {};
        const auto n=sp.size();
        if(!state.has("positions")||state["positions"].get_type()!=Variant::PACKED_VECTOR3_ARRAY)return {};
        const PackedVector3Array points=state["positions"];if(points.size()!=n)return {};
        for(auto p:points)if(!p.is_finite())return {};
#define FLOAT_INPUT(name) PackedFloat64Array name;if(!floats(state,#name,n,name))return {}
        FLOAT_INPUT(size);FLOAT_INPUT(age_years);FLOAT_INPUT(last_supply);FLOAT_INPUT(last_nutrient);
        FLOAT_INPUT(biomass_c);FLOAT_INPUT(biomass_n);FLOAT_INPUT(biomass_p);
        FLOAT_INPUT(seed_c);FLOAT_INPUT(seed_n);FLOAT_INPUT(seed_p);FLOAT_INPUT(leaf_carbon);FLOAT_INPUT(reserved_seed_c);
#undef FLOAT_INPUT
#define CTX_INPUT(name,count) PackedFloat64Array name;if(!floats(ctx,#name,count,name))return {}
        CTX_INPUT(growth_c,n);CTX_INPUT(nutrient_n,n);CTX_INPUT(nutrient_p,n);CTX_INPUT(nitrogen,n);CTX_INPUT(phosphorus,n);CTX_INPUT(reproduction,ts.size());
#undef CTX_INPUT
        const double climate_growth=ctx.get("climate_growth",0.0);if(!std::isfinite(climate_growth))return {};
        // Validate counters before the first inter-owner callback.
        const char *keys[]={"exported_kg_c","implicit_nutrient_n_kg","implicit_nutrient_p_kg","soil_uptake_n_kg","soil_uptake_p_kg","photosynthesized_kg_c"};
        double sums[6];for(int j=0;j<6;++j){sums[j]=state.get(keys[j],0.0);if(!std::isfinite(sums[j]))return {};}
        // Callbacks may read/mutate their own finite pools, but must not inspect
        // partially updated plant arrays: these detached arrays publish on return.
        auto *sz=size.ptrw(),*bc=biomass_c.ptrw(),*bn=biomass_n.ptrw(),*bp=biomass_p.ptrw();
        auto *sc=seed_c.ptrw(),*sn=seed_n.ptrw(),*sph=seed_p.ptrw(),*lc=leaf_carbon.ptrw(),*ln=last_nutrient.ptrw();
        volatile double cube_root=1.0/3.0;
        for(int64_t i=0;i<n;++i)if(alive[i]) {
            const auto &t=ts[sp[i]];double take_n=nitrogen[i],take_p=phosphorus[i];
            if(trade.is_valid() && t.ecto && (take_n<nutrient_n[i] || take_p<nutrient_p[i])) {
                PackedFloat64Array exchange=trade.call(points[i],std::max(0.0,nutrient_n[i]-take_n),std::max(0.0,nutrient_p[i]-take_p),std::min(bc[i]*.001,growth_c[i]*.2));
                ERR_FAIL_COND_V(exchange.size()!=3,Dictionary());
                bc[i]-=exchange[0];sums[0]+=exchange[0];take_n+=exchange[1];take_p+=exchange[2];
            }
            const double gained=std::min(growth_c[i],std::min(take_n*t.cn,take_p*t.cp));
            const double used_n=gained/t.cn,used_p=gained/t.cp;
            if(refund.is_valid() && (take_n>used_n || take_p>used_p))
                refund.call(points[i],0.0,std::max(0.0,take_n-used_n),std::max(0.0,take_p-used_p),false);
            else if(!refund.is_valid()){sums[1]+=used_n;sums[2]+=used_p;}
            sums[3]+=used_n;sums[4]+=used_p;
            bc[i]+=gained;bn[i]+=used_n;bp[i]+=used_p;sums[5]+=gained;
            ln[i]=growth_c[i]>0?gained/growth_c[i]:1.0;
            const double before=sz[i];sz[i]=std::pow(std::max(0.0,bc[i]/t.carbon),cube_root);
            if(growth_c[i]==0)sz[i]=before;
            if(age_years[i]>=t.mature && climate_growth>0 && last_supply[i]>0) {
                double fraction=reproduction[sp[i]];
                if(t.fruit) {
                    const double poll=(pollination.is_valid()&&t.insect)?double(pollination.call(points[i])):1.0;
                    fraction*=t.flowering*poll;
                }
                const double c=bc[i]*fraction;
                bc[i]-=c;bn[i]-=c/t.cn;bp[i]-=c/t.cp;
                sc[i]+=c;sn[i]+=c/t.cn;sph[i]+=c/t.cp;
                if(c>0)sz[i]=std::pow(bc[i]/t.carbon,cube_root);
            }
            lc[i]=std::min(lc[i],bc[i]);
        }
        PackedFloat64Array fruit;fruit.resize(n);auto *fc=fruit.ptrw();
        for(int64_t i=0;i<n;++i)fc[i]=(ts[sp[i]].ripe&&alive[i])?std::max(0.0,sc[i]-reserved_seed_c[i]):0.0;
        Dictionary out;
#define OUTPUT(name) out[#name]=name
        OUTPUT(size);OUTPUT(biomass_c);OUTPUT(biomass_n);OUTPUT(biomass_p);OUTPUT(seed_c);OUTPUT(seed_n);OUTPUT(seed_p);OUTPUT(leaf_carbon);OUTPUT(last_nutrient);
#undef OUTPUT
        out["fruit_c"]=fruit;for(int j=0;j<6;++j)out[keys[j]]=sums[j];return out;
    }
};
