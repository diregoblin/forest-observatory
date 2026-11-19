#pragma once
#include <algorithm>
#include <cmath>
#include <vector>
namespace forest {
// Explicit first-order bedload approximation. Each internal face has one donor
// and recipient; finite loose substrate and a summed-donor limit prevent creation.
// No suspended load, boundary sediment export, or calibrated erosion law.
struct SoilTransport {
    bool valid=false;
    std::vector<int> from,to;
    std::vector<double> fraction,loose;
    double moved_kg=0;
};
inline SoilTransport soil_transport(const std::vector<double> &bed,const std::vector<double> &h,
        const std::vector<double> &qx,const std::vector<double> &qz,const std::vector<double> &roots,
        const std::vector<double> &cover,const std::vector<double> &loose,double dt,double dx,int n) {
    SoilTransport r;const auto count=std::size_t(n)*n;
    if(n<2||n>4096||!std::isfinite(dt)||dt<0||!std::isfinite(dx)||dx<=0) return r;
    for(const auto *a:{&bed,&h,&qx,&qz,&roots,&cover,&loose}) {
        if(a->size()!=count)return r;
        for(double v:*a)if(!std::isfinite(v))return r;
    }
    for(std::size_t k=0;k<count;++k)if(h[k]<0||roots[k]<0||cover[k]<0||loose[k]<0)return r;
    std::vector<double> requested(count,0),mass;
    const double area=dx*dx;
    auto face=[&](int a,int b,double q) {
        if(q==0)return;
        int donor=q>0?a:b, recipient=q>0?b:a;
        const double slope=std::max(0.0,(bed[donor]-bed[recipient])/dx);
        const double speed=std::abs(q)/std::max(.005,h[donor]);
        // Finite mobility, SI time, root binding and aboveground protection.
        const double rate=.015*std::max(0.0,speed-.08)*std::min(1.0,slope*4+.02)*
            std::exp(-4*roots[donor])*(1-.9*std::clamp(cover[donor],0.0,1.0));
        const double kg=rate*dt*area;
        if(kg<=1e-12||loose[donor]<=0)return;
        r.from.push_back(donor);r.to.push_back(recipient);mass.push_back(kg);requested[donor]+=kg;
    };
    for(int z=0;z<n;++z)for(int x=0;x<n;++x) {
        int k=z*n+x;if(x+1<n)face(k,k+1,qx[k]);if(z+1<n)face(k,k+n,qz[k]);
    }
    r.loose=loose;
    for(std::size_t e=0;e<mass.size();++e) {
        const int a=r.from[e],b=r.to[e];
        const double kg=mass[e]*std::min(1.0,loose[a]*area*.05/requested[a]);
        r.fraction.push_back(kg/(loose[a]*area));
        r.loose[a]-=kg/area;r.loose[b]+=kg/area;r.moved_kg+=kg;
    }
    r.valid=true;return r;
}
inline std::vector<double> resample_ground(const std::vector<double> &base,const std::vector<double> &offset,int n,int target) {
    if(n<2||target<2||base.size()!=std::size_t(target)*target||offset.size()!=std::size_t(n)*n)return {};
    std::vector<double> result=base;
    for(int z=0;z<target;++z)for(int x=0;x<target;++x) {
        double u=double(x)*n/target-.5,v=double(z)*n/target-.5;
        int ix=int(std::floor(u)),iz=int(std::floor(v));double fx=u-ix,fz=v-iz;
        int a=std::clamp(ix,0,n-1),b=std::clamp(ix+1,0,n-1);
        int c=std::clamp(iz,0,n-1)*n,d=std::clamp(iz+1,0,n-1)*n;
        result[z*target+x]+=(offset[c+a]*(1-fx)+offset[c+b]*fx)*(1-fz)+
            (offset[d+a]*(1-fx)+offset[d+b]*fx)*fz;
    }
    return result;
}
}
