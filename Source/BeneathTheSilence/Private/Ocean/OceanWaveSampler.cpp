#include "Ocean/OceanWaveSampler.h"

#include "Engine/World.h"
#include "WaterBodyComponent.h"
#include "WaterSubsystem.h"
#include "WaterWaves.h"

namespace BeneathOceanDetail
{
	/**
	 * C++20 concept-guarded query so compilation stays rock-solid across UE 5.7 - 5.9
	 * Water plugin revisions while always calling the live GPU-matched wave function.
	 */
	template <typename TWaterComp>
	bool TrySampleWaterBodyComponent(const TWaterComp* OceanComp, float BaseZ, float WaterTime, const FVector& WorldPos, float& OutZ)
	{
		if (!OceanComp)
		{
			return false;
		}

		auto ExtractZFromResult = [](const FWaterBodyQueryResult& QueryResult, float& OutHeightZ) -> bool
		{
			if (QueryResult.IsInExclusionVolume())
			{
				return false;
			}
			if constexpr (requires { QueryResult.GetWaterSurfaceLocation(); })
			{
				OutHeightZ = QueryResult.GetWaterSurfaceLocation().Z;
				return true;
			}
			else if constexpr (requires { QueryResult.GetWaveInfo(); })
			{
				OutHeightZ = QueryResult.GetWaveInfo().TargetPos.Z;
				return true;
			}
			else
			{
				return false;
			}
		};

		const EWaterBodyQueryFlags QueryFlags = EWaterBodyQueryFlags::ComputeLocation | EWaterBodyQueryFlags::IncludeWaves;

		// UE 5.9 preferred path A: TryQueryWaterInfoClosestToWorldLocation returning TOptional<FWaterBodyQueryResult>
		if constexpr (requires(const TWaterComp* C, const FVector& P, EWaterBodyQueryFlags F) {
			C->TryQueryWaterInfoClosestToWorldLocation(P, F).IsSet();
		})
		{
			const auto OptionalResult = OceanComp->TryQueryWaterInfoClosestToWorldLocation(WorldPos, QueryFlags);
			if (OptionalResult.IsSet() && ExtractZFromResult(OptionalResult.GetValue(), OutZ))
			{
				return true;
			}
		}
		// UE 5.9 preferred path B: TryQueryWaterInfoClosestToWorldLocation(Pos, Flags, OutResult) -> bool
		else if constexpr (requires(const TWaterComp* C, const FVector& P, EWaterBodyQueryFlags F, FWaterBodyQueryResult& R) {
			static_cast<bool>(C->TryQueryWaterInfoClosestToWorldLocation(P, F, R));
		})
		{
			FWaterBodyQueryResult QueryResult;
			if (OceanComp->TryQueryWaterInfoClosestToWorldLocation(WorldPos, QueryFlags, QueryResult)
				&& ExtractZFromResult(QueryResult, OutZ))
			{
				return true;
			}
		}
		// Fallback path
		else if constexpr (requires(const TWaterComp* C, const FVector& P, EWaterBodyQueryFlags F) {
			C->QueryWaterInfoClosestToWorldLocation(P, F);
		})
		{
			PRAGMA_DISABLE_DEPRECATION_WARNINGS
			const FWaterBodyQueryResult QueryResult = OceanComp->QueryWaterInfoClosestToWorldLocation(WorldPos, QueryFlags);
			PRAGMA_ENABLE_DEPRECATION_WARNINGS
			if (ExtractZFromResult(QueryResult, OutZ))
			{
				return true;
			}
		}

		// Secondary path: direct UWaterWaves evaluation
		if constexpr (requires(const TWaterComp* C) { C->GetWaterWaves(); })
		{
			if (const auto* WavesBase = OceanComp->GetWaterWaves())
			{
				const UWaterWaves* Waves = nullptr;
				if constexpr (requires { WavesBase->GetWaterWaves(); })
				{
					Waves = WavesBase->GetWaterWaves();
				}
				else
				{
					Waves = Cast<UWaterWaves>(WavesBase);
				}

				if (Waves)
				{
					if constexpr (requires(const UWaterWaves* W, const FVector& P, float D, float T) {
						W->GetSimpleWaveHeightAtPosition(P, D, T);
					})
					{
						const float WaveOffset = Waves->GetSimpleWaveHeightAtPosition(WorldPos, 5000.0f, WaterTime);
						OutZ = BaseZ + WaveOffset;
						return true;
					}
				}
			}
		}

		return false;
	}
}

float FOceanWaveSampler::GetWaterTimeSeconds(const UWorld* World)
{
	if (!World)
	{
		return 0.0f;
	}

	if (UWaterSubsystem* WaterSubsystem = UWaterSubsystem::GetWaterSubsystem(World))
	{
		return WaterSubsystem->GetWaterTimeSeconds();
	}

	return World->GetTimeSeconds();
}

bool FOceanWaveSampler::HasActiveOceanWaterBody(const UWorld* World)
{
	if (!World)
	{
		return false;
	}

	if (UWaterSubsystem* WaterSubsystem = UWaterSubsystem::GetWaterSubsystem(World))
	{
		return WaterSubsystem->GetOceanBodyComponent().IsValid();
	}

	return false;
}

FOceanWaveSampler::FSampleResult FOceanWaveSampler::SampleSurfaceHeight(const UWorld* World, const FVector& WorldLocation, float FallbackSwellScale)
{
	FSampleResult Result;
	if (!World)
	{
		return Result;
	}

	auto IsSaneHeight = [](float Z) -> bool
	{
		return FMath::IsFinite(Z) && FMath::Abs(Z) < 1.0e7f;
	};

	if (UWaterSubsystem* WaterSubsystem = UWaterSubsystem::GetWaterSubsystem(World))
	{
		const UWaterBodyComponent* OceanComp = WaterSubsystem->GetOceanBodyComponent().Get();
		const float RawBaseZ = OceanComp ? WaterSubsystem->GetOceanTotalHeight() : 0.0f;
		const float BaseZ = IsSaneHeight(RawBaseZ) ? RawBaseZ : 0.0f;
		const float RawTime = WaterSubsystem->GetWaterTimeSeconds();
		const float WaterTime = FMath::IsFinite(RawTime) ? RawTime : World->GetTimeSeconds();

		if (OceanComp)
		{
			float LiveZ = BaseZ;
			if (BeneathOceanDetail::TrySampleWaterBodyComponent(OceanComp, BaseZ, WaterTime, WorldLocation, LiveZ) && IsSaneHeight(LiveZ))
			{
				Result.SurfaceZ = LiveZ;
				Result.bFromWaterPlugin = true;
				return Result;
			}
		}

		Result.SurfaceZ = BaseZ + EvaluateFallbackSwellZ(WorldLocation, WaterTime, FallbackSwellScale);
		Result.bFromWaterPlugin = false;
		return Result;
	}

	Result.SurfaceZ = EvaluateFallbackSwellZ(WorldLocation, World->GetTimeSeconds(), FallbackSwellScale);
	Result.bFromWaterPlugin = false;
	return Result;
}

float FOceanWaveSampler::EvaluateFallbackSwellZ(const FVector& WorldLocation, float TimeSeconds, float SwellScale)
{
	// 4-component deep-ocean swell (Unreal units = centimeters)
	struct FWaveBand
	{
		float DirX;
		float DirY;
		float WavelengthCm;
		float AmplitudeCm;
		float SpeedScale;
	};

	static constexpr FWaveBand Bands[4] = {
		{  0.86f,  0.51f, 6800.0f, 58.0f, 1.00f },
		{  0.32f,  0.95f, 4100.0f, 34.0f, 1.12f },
		{ -0.64f,  0.77f, 2400.0f, 18.0f, 1.25f },
		{  0.97f, -0.24f, 1450.0f,  9.5f, 1.38f }
	};

	float TotalZ = 0.0f;
	for (const FWaveBand& Band : Bands)
	{
		const float K = TWO_PI / Band.WavelengthCm;
		const float Omega = FMath::Sqrt(981.0f * K) * Band.SpeedScale;
		const float Phase = K * (Band.DirX * WorldLocation.X + Band.DirY * WorldLocation.Y) - Omega * TimeSeconds;
		TotalZ += FMath::Sin(Phase) * Band.AmplitudeCm;
	}

	return TotalZ * FMath::Max(0.0f, SwellScale);
}
