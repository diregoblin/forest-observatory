#include "hydro.hpp"
#include "soil.hpp"
#include "restoration.hpp"
#include <iostream>
#include <numeric>
#include <stdexcept>
using namespace forest;
static void require(bool v,const char *msg){if(!v)throw std::runtime_error(msg);}
static void near(double a,double b){require(std::abs(a-b)<1e-8,"independent expected balance");}
int main(){try{
    std::vector<double> bed(16),h(16,.1),q(16,.2),zero(16,0),loose(16,325),roots(16,1);
    for(int k=0;k<16;++k)bed[k]=10-(k%4)*.1;
    auto dry=soil_transport(bed,h,zero,zero,zero,zero,loose,10,4,4);
    require(dry.valid&&dry.moved_kg==0&&dry.loose==loose,"zero-flow null");
    auto bare=soil_transport(bed,h,q,zero,zero,zero,loose,10,4,4);
    auto rooted=soil_transport(bed,h,q,zero,roots,zero,loose,10,4,4);
    require(bare.valid&&bare.moved_kg>0&&rooted.moved_kg<bare.moved_kg*.03,"roots suppress detachment");
    near(std::accumulate(bare.loose.begin(),bare.loose.end(),0.0),325*16);
    require(bare.loose[0]<325&&bare.loose[3]>325,"erosion upstream and deposition downstream");
    auto large=soil_transport(bed,h,q,q,zero,zero,loose,1e10,4,4);
    require(large.valid,"large step");for(double v:large.loose)require(v>=0,"finite donor");
    Soil soil;require(soil.initialize(4,4),"soil init");
    require(soil.add_patch(8,.5,0,0)==0,"fine patch");
    const auto before=soil.total();const double donor=soil.at(.25,.25)->organic.c;
    require(soil.transport({0},{1},{.25}),"mixed-grid transport");
    near(soil.at(.25,.25)->organic.c,donor*.75);
    // Cell one receives quarter of the former donor's 16 m² inventory.
    near(soil.cells[1].organic.c,2*16+2*16*.25);
    near(soil.total().c,before.c);near(soil.total().n,before.n);near(soil.total().p,before.p);
    near(soil.error().c,0);require(soil.finite_state(),"surface subset preserved");
    auto saved=soil.total();require(!soil.transport({0,0},{1,2},{.6,.6}),"summed-donor rejection");near(soil.total().c,saved.c);
    Hydro water;Parameters p;p.source_m3_s=0;p.outlet=false;p.evaporation_m_s=0;
    require(water.initialize(4,4,p,std::vector<double>(16,0),h,std::vector<double>(16,.2),{}),"water init");
    Hydro structured=water;structured.infiltration_factor.assign(16,2);
    require(water.advance(10,false)&&structured.advance(10,false),"water advance");
    require(structured.infiltrated_m3>water.infiltrated_m3,"structure changes actual infiltration");
    near(water.balance_error_m3(),0);near(structured.balance_error_m3(),0);
    auto ground=resample_ground(std::vector<double>(64,5),std::vector<double>(16,1),4,8);
    for(double v:ground)near(v,6);
    std::cout<<"{\"passed\":true,\"zero_flow_null\":true,\"root_binding\":true,\"bedload_balance\":true,\"refined_cnp_transport\":true,\"infiltration_balance\":true}\n";
}catch(const std::exception&e){std::cerr<<e.what()<<'\n';return 1;}}
