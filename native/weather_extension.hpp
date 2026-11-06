#pragma once
#include "weather_field.hpp"
#include <godot_cpp/variant/vector2.hpp>

class ForestWeatherFieldNative : public RefCounted {
    GDCLASS(ForestWeatherFieldNative,RefCounted);
    forest::CloudField field;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("configure","size","span_m","density"),&ForestWeatherFieldNative::configure);
        ClassDB::bind_method(D_METHOD("sample_grid","resolution","extent_m","offset_m","cover","potential_m_s","uniform_liquid_m_s"),&ForestWeatherFieldNative::sample_grid,DEFVAL(0.0));
        ClassDB::bind_method(D_METHOD("sample_density","x","z","extent_m","offset_m"),&ForestWeatherFieldNative::sample_density);
        ClassDB::bind_method(D_METHOD("behavior_at","climate","point","extent_m"),&ForestWeatherFieldNative::behavior_at);
        ClassDB::bind_method(D_METHOD("sample_spatial_grid","resolution","extent_m","offset_m","coarse_n","cover","potential_m_s","temperature_c","uniform_liquid_m_s"),&ForestWeatherFieldNative::sample_spatial_grid);
    }
public:
    bool configure(int size,double span,const PackedFloat64Array &values) {
        return field.configure(size,span,unpack(values));
    }
    double sample_density(double x,double z,double extent,const Vector2 &offset) const {
        return field.sample(x,z,extent,offset.x,offset.y);
    }
    PackedFloat64Array behavior_at(const Dictionary &climate, const Vector3 &point, double extent) const {
        PackedFloat64Array result;
        if (!climate.has("front_extent_m") || field.n == 0 || !point.is_finite() || !std::isfinite(extent) || extent <= 0) return result;
        const int first = climate.get("front_first", -1), last = climate.get("front_last", -1);
        const double front_extent = climate.get("front_extent_m", 0.0), speed = climate.get("front_speed_m_s", 0.0);
        const double time = climate.get("weather_time_s", 0.0), temperature = climate.get("front_temperature_c", 0.0);
        const Vector2 offset = climate.get("cloud_offset_m", Vector2());
        if (first < 0 || last < first || last - first > 1024 || !std::isfinite(front_extent) || front_extent <= 0 ||
                !std::isfinite(speed) || speed <= 0 || !std::isfinite(time) || !std::isfinite(temperature) || !offset.is_finite()) return result;
        auto key = [](int i, const char *suffix) { return String("front_") + String::num_int64(i) + suffix; };
        auto direction = [](int i) { return Vector2::from_angle(real_t(.4 + i * .71)); };
        std::vector<Vector2> cr, wt;
        for (int i = first; i <= last; ++i) {
            const String ck = key(i, "_cloud_rain"), wk = key(i, "_wind_temp");
            if (!climate.has(ck) || !climate.has(wk) || climate[ck].get_type() != Variant::VECTOR2 || climate[wk].get_type() != Variant::VECTOR2) return result;
            const Vector2 c = climate[ck], w = climate[wk];
            if (!c.is_finite() || !w.is_finite()) return result;
            cr.push_back(c); wt.push_back(w);
        }
        Vector2 cloud_rain = cr[0], wind_temp = wt[0];
        Vector2 wind = direction(first) * wind_temp.x;
        for (int i = first; i < last; ++i) {
            const double lag = (Vector2(point.x, point.z) - Vector2(1, 1) * real_t(front_extent) * real_t(.5)).dot(direction(i + 1)) / speed;
            const double phase = forest::CloudField::smooth(.12, .82, (time - lag - i * 85.0) / 85.0);
            cloud_rain = cloud_rain.lerp(cr[i + 1 - first], real_t(phase));
            wind_temp = wind_temp.lerp(wt[i + 1 - first], real_t(phase));
            wind = wind.lerp(direction(i + 1) * wt[i + 1 - first].x, real_t(phase));
        }
        const int forced = climate.get("front_forced", -1);
        const double until = climate.get("front_forced_until_s", 0.0);
        if (forced >= 0 && time < until) cloud_rain = forced == 1 ? Vector2(.96, 1) : Vector2(.16, 0);
        const double threshold = .69 - .32 * double(cloud_rain.x);
        double rain = temperature + wind_temp.y > 0 ? double(cloud_rain.y) : 0.0;
        rain *= forest::CloudField::smooth(threshold + .10, threshold + .24, field.sample(point.x, point.z, extent, offset.x, offset.y));
        result.append(double(wind.length())); result.append(rain);
        return result;
    }
    Dictionary sample_grid(int resolution,double extent,const Vector2 &offset,double cover,
                           double potential,double uniform_liquid) const {
        Dictionary result;
        if (field.n == 0 || resolution < 2 || resolution > 2048 ||
            !std::isfinite(extent) || extent <= 0 || !offset.is_finite() ||
            !std::isfinite(cover) || cover < 0 || cover > 1 ||
            !std::isfinite(potential) || potential < 0 ||
            !std::isfinite(uniform_liquid) || uniform_liquid < 0) return result;
        PackedFloat64Array rates; rates.resize(resolution*resolution);
        double *out = rates.ptrw(), sum=0;
        const double dx=extent/resolution;
        for (int z=0;z<resolution;++z) for(int x=0;x<resolution;++x) {
            const double rate=potential*forest::CloudField::rain_weight(
                field.sample((x+.5)*dx,(z+.5)*dx,extent,offset.x,offset.y),cover);
            out[z*resolution+x]=rate+uniform_liquid;
            sum+=rate;
        }
        result["rates"]=rates;
        result["mean_precipitation_m_s"]=sum/(resolution*resolution);
        return result;
    }
    static double interpolate(const PackedFloat64Array &values, int n, double u, double v) {
        const double x=std::clamp(u,0.0,1.0)*n-.5, z=std::clamp(v,0.0,1.0)*n-.5;
        const int ix=static_cast<int>(std::floor(x)), iz=static_cast<int>(std::floor(z));
        const double wx=x-ix, wz=z-iz;
        auto at=[&](int a,int b){return values[std::clamp(b,0,n-1)*n+std::clamp(a,0,n-1)];};
        return (at(ix,iz)*(1-wx)+at(ix+1,iz)*wx)*(1-wz)+
               (at(ix,iz+1)*(1-wx)+at(ix+1,iz+1)*wx)*wz;
    }
    Dictionary sample_spatial_grid(int resolution,double extent,const Vector2 &offset,int coarse_n,
                                  const PackedFloat64Array &cover,const PackedFloat64Array &potential,
                                  const PackedFloat64Array &temperature,double uniform_liquid) const {
        Dictionary result;
        if (field.n==0 || resolution<2 || resolution>2048 || coarse_n<2 || coarse_n>256 ||
            !std::isfinite(extent) || extent<=0 || !offset.is_finite() ||
            !std::isfinite(uniform_liquid) || uniform_liquid<0 ||
            cover.size()!=coarse_n*coarse_n || potential.size()!=cover.size() ||
            temperature.size()!=cover.size()) return result;
        for(int i=0;i<cover.size();++i)
            if(!std::isfinite(cover[i]) || cover[i]<0 || cover[i]>1 ||
               !std::isfinite(potential[i]) || potential[i]<0 || !std::isfinite(temperature[i])) return result;
        PackedFloat64Array rates; rates.resize(resolution*resolution);
        double *out=rates.ptrw(), precipitation=0, liquid=0;
        for(int z=0;z<resolution;++z) for(int x=0;x<resolution;++x){
            const double u=(x+.5)/resolution, v=(z+.5)/resolution;
            const double c=interpolate(cover,coarse_n,u,v);
            const double rate=interpolate(potential,coarse_n,u,v)*forest::CloudField::rain_weight(
                field.sample(u*extent,v*extent,extent,offset.x,offset.y),c);
            const double rain=interpolate(temperature,coarse_n,u,v)>0 ? rate : 0;
            out[z*resolution+x]=rain+uniform_liquid;
            precipitation+=rate; liquid+=rain;
        }
        result["rates"]=rates;
        result["mean_precipitation_m_s"]=precipitation/(resolution*resolution);
        result["mean_liquid_m_s"]=liquid/(resolution*resolution);
        return result;
    }

};
