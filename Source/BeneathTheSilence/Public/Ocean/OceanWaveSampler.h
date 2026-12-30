#pragma once

#include "CoreMinimal.h"

/**
 * Samples live ocean surface height (in Unreal centimeters) from UE5's Water plugin
 * when a WaterBodyOcean is present in the level, falling back seamlessly to a
 * calibrated multi-directional Gerstner ocean swell when testing without a water body.
 */
class BENEATHTHESILENCE_API FOceanWaveSampler
{
public:
	struct FSampleResult
	{
		float SurfaceZ = 0.0f;
		bool bFromWaterPlugin = false;
	};

	static FSampleResult SampleSurfaceHeight(const UWorld* World, const FVector& WorldLocation, float FallbackSwellScale = 1.0f);
	static float GetWaterTimeSeconds(const UWorld* World);
	static bool HasActiveOceanWaterBody(const UWorld* World);

private:
	static float EvaluateFallbackSwellZ(const FVector& WorldLocation, float TimeSeconds, float SwellScale);
};
