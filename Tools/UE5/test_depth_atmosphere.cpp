// Standalone test. Compile with a C++17 compiler outside Unreal.
#include "../../Source/BeneathTheSilence/Private/Ocean/DepthAtmosphere.h"
#include <cassert>
#include <cmath>
#include <iostream>
int main()
{
	using namespace BTSDepth;
	auto previous=Evaluate(-1.f);
	for(int i=0;i<=70000;++i)
	{
		const float depth=i*.01f;
		auto p=Evaluate(depth);
		assert(p.Sun>=0.f && p.Sun<=previous.Sun+1e-6f);
		assert(p.Ambient>=0.f && p.Ambient<=previous.Ambient+1e-6f);
		assert(p.Haze<=1.f && p.Haze>=previous.Haze-1e-6f);
		assert(std::abs(previous.Sun-p.Sun)<.0003f);
		assert(std::abs(previous.Ambient-p.Ambient)<.0003f);
		assert(std::abs(previous.Haze-p.Haze)<.0003f);
		assert(std::abs(previous.Red-p.Red)<.0003f);
		assert(std::abs(previous.Green-p.Green)<.0003f);
		assert(std::abs(previous.Blue-p.Blue)<.0003f);
		previous=p;
	}
	for(auto a:Anchors)
	{
		const auto p=Evaluate(a.Metres);
		assert(std::abs(p.Sun-a.Value.Sun)<1e-6f);
		assert(std::abs(p.Ambient-a.Value.Ambient)<1e-6f);
		std::cout<<a.Metres<<" m: "<<p.Sun<<" sun, "<<p.Ambient<<" ambient\n";
	}
	assert(Evaluate(15000.f).Sun==0.f && Evaluate(15000.f).Ambient<.01f);
}
