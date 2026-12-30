#pragma once

#include "CoreMinimal.h"
#include "OceanWaveSampler.generated.h"

UENUM(BlueprintType)
enum class EOceanSeaState : uint8
{
	GlassyCalm   UMETA(DisplayName = "Glassy Calm (~0.3m)"),
	GentleBreeze UMETA(DisplayName = "Gentle Breeze (~0.8m)"),
	OpenOcean    UMETA(DisplayName = "Open Ocean (~1.6m)"),
	RoughSeas    UMETA(DisplayName = "Rough Seas (~2.8m)"),
	AtlanticGale UMETA(DisplayName = "Atlantic Gale (~4.4m)"),
	RogueStorm   UMETA(DisplayName = "Rogue Storm (~6.2m)")
};

struct BENEATHTHESILENCE_API FOceanWaveParams
{
	EOceanSeaState SeaState = EOceanSeaState::OpenOcean;
	float WaveHeightScale = 1.0f;      // Multiplier (0.2x - 2.5x)
	float WindDirectionDeg = 35.0f;    // Dominant swell direction (0 - 360 deg)
	float SteepnessScale = 1.0f;       // Crest sharpness multiplier
};

/**
 * Samples live ocean surface height (Unreal cm) from UE 5.9's WaterBodyOcean
 * and updates its live Gerstner wave generator in real time when sea state,
 * wave height scale, or wind angle changes.
 */
class BENEATHTHESILENCE_API FOceanWaveSampler
{
public:
	struct FSampleResult
	{
		float SurfaceZ = 0.0f;
		bool bFromWaterPlugin = false;
	};

	static FSampleResult SampleSurfaceHeight(const UWorld* World, const FVector& WorldLocation, const FOceanWaveParams& Params);
	static FSampleResult SampleSurfaceHeight(const UWorld* World, const FVector& WorldLocation, float FallbackSwellScale = 1.0f);

	/** Pushes SeaState + WaveHeightScale + WindDirection live into UE 5.9's WaterBodyOcean Gerstner waves. */
	static bool ApplyLiveOceanWaves(UWorld* World, const FOceanWaveParams& Params);

	static float GetEstimatedSignificantWaveHeightMeters(const FOceanWaveParams& Params);
	static FString GetSeaStateDisplayName(EOceanSeaState SeaState);

	static float GetWaterTimeSeconds(const UWorld* World);
	static bool HasActiveOceanWaterBody(const UWorld* World);

private:
	struct FSeaStateSpec
	{
		int32 NumWaves;
		float MinWavelengthCm;
		float MaxWavelengthCm;
		float MinAmplitudeCm;
		float MaxAmplitudeCm;
		float SmallSteepness;
		float LargeSteepness;
		float AngularSpreadDeg;
		float ApproxSigHeightM;
	};

	static FSeaStateSpec GetSeaStateSpec(EOceanSeaState SeaState);
	static float EvaluateFallbackSwellZ(const FVector& WorldLocation, float TimeSeconds, const FOceanWaveParams& Params);
};
