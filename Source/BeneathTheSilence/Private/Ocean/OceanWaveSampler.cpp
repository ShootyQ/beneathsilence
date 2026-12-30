#include "Ocean/OceanWaveSampler.h"

#include "Engine/World.h"
#include "GerstnerWaterWaves.h"
#include "WaterBodyActor.h"
#include "WaterBodyComponent.h"
#include "WaterSubsystem.h"
#include "WaterWaves.h"

namespace BeneathOceanDetail
{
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

		// UE 5.9 preferred path A: TryQueryWaterInfoClosestToWorldLocation returning TOptional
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
				const UWaterWaves* Waves = Cast<UWaterWaves>(WavesBase);
				if (!Waves)
				{
					if constexpr (requires { const_cast<UWaterWavesBase*>(WavesBase)->GetWaterWaves(); })
					{
						Waves = const_cast<UWaterWavesBase*>(WavesBase)->GetWaterWaves();
					}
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

	template <typename TGerstner>
	void TriggerRecomputeWaves(TGerstner* Waves)
	{
		if (!Waves)
		{
			return;
		}
		if constexpr (requires(TGerstner* W) { W->RecomputeWaves(true); })
		{
			Waves->RecomputeWaves(true);
		}
		else if constexpr (requires(TGerstner* W) { W->RecomputeWaves(); })
		{
			Waves->RecomputeWaves();
		}
	}

	template <typename TOceanActor, typename TOceanComp>
	void AttachWavesToOcean(TOceanActor* OceanActor, TOceanComp* OceanComp, UWaterWavesBase* WavesObj)
	{
		if (OceanActor)
		{
			if constexpr (requires(TOceanActor* A, UWaterWavesBase* W) { A->SetWaterWaves(W); })
			{
				OceanActor->SetWaterWaves(WavesObj);
			}
		}
		if (OceanComp)
		{
			if constexpr (requires(TOceanComp* C, UWaterWavesBase* W) { C->SetWaterWaves(W); })
			{
				OceanComp->SetWaterWaves(WavesObj);
			}
			if constexpr (requires(TOceanComp* C) { C->UpdateWaterBodyRenderData(); })
			{
				OceanComp->UpdateWaterBodyRenderData();
			}
			else if constexpr (requires(TOceanComp* C) { C->OnWaterBodyChanged(true, false, false); })
			{
				OceanComp->OnWaterBodyChanged(true, false, false);
			}
		}
	}
}

FOceanWaveSampler::FSeaStateSpec FOceanWaveSampler::GetSeaStateSpec(EOceanSeaState SeaState)
{
	// Wavelengths & amplitudes in Unreal centimeters (100 cm = 1 m)
	switch (SeaState)
	{
	case EOceanSeaState::GlassyCalm:
		return { 6,  900.0f,  4200.0f,   2.5f,   11.0f, 0.14f, 0.10f, 45.0f, 0.28f };
	case EOceanSeaState::GentleBreeze:
		return { 8, 1200.0f,  6200.0f,   6.0f,   32.0f, 0.26f, 0.18f, 42.0f, 0.80f };
	case EOceanSeaState::OpenOcean:
		return { 10, 1500.0f, 8800.0f,  12.0f,   66.0f, 0.40f, 0.28f, 38.0f, 1.65f };
	case EOceanSeaState::RoughSeas:
		return { 12, 1800.0f, 11800.0f, 20.0f,  118.0f, 0.54f, 0.38f, 35.0f, 2.85f };
	case EOceanSeaState::AtlanticGale:
		return { 14, 2100.0f, 15200.0f, 30.0f,  188.0f, 0.68f, 0.48f, 32.0f, 4.45f };
	case EOceanSeaState::RogueStorm:
		return { 16, 2400.0f, 19500.0f, 42.0f,  265.0f, 0.80f, 0.56f, 28.0f, 6.20f };
	default:
		return { 10, 1500.0f, 8800.0f,  12.0f,   66.0f, 0.40f, 0.28f, 38.0f, 1.65f };
	}
}

float FOceanWaveSampler::GetEstimatedSignificantWaveHeightMeters(const FOceanWaveParams& Params)
{
	return GetSeaStateSpec(Params.SeaState).ApproxSigHeightM * FMath::Clamp(Params.WaveHeightScale, 0.15f, 3.0f);
}

FString FOceanWaveSampler::GetSeaStateDisplayName(EOceanSeaState SeaState)
{
	switch (SeaState)
	{
	case EOceanSeaState::GlassyCalm:   return TEXT("Glassy Calm");
	case EOceanSeaState::GentleBreeze: return TEXT("Gentle Breeze");
	case EOceanSeaState::OpenOcean:    return TEXT("Open Ocean");
	case EOceanSeaState::RoughSeas:    return TEXT("Rough Seas");
	case EOceanSeaState::AtlanticGale: return TEXT("Atlantic Gale");
	case EOceanSeaState::RogueStorm:   return TEXT("Rogue Storm");
	default:                           return TEXT("Open Ocean");
	}
}

bool FOceanWaveSampler::ApplyLiveOceanWaves(UWorld* World, const FOceanWaveParams& Params)
{
	if (!World)
	{
		return false;
	}

	UWaterSubsystem* WaterSubsystem = UWaterSubsystem::GetWaterSubsystem(World);
	if (!WaterSubsystem)
	{
		return false;
	}

	UWaterBodyComponent* OceanComp = WaterSubsystem->GetOceanBodyComponent().Get();
	if (!OceanComp)
	{
		return false;
	}

	AWaterBody* OceanActor = Cast<AWaterBody>(OceanComp->GetOwner());
	const FSeaStateSpec Spec = GetSeaStateSpec(Params.SeaState);
	const float AmpScale = FMath::Clamp(Params.WaveHeightScale, 0.15f, 3.0f);
	const float SteepScale = FMath::Clamp(Params.SteepnessScale, 0.25f, 1.5f);

	// Reuse existing runtime-owned UGerstnerWaterWaves on this OceanActor or create a fresh transient one
	// (never mutate shared Engine /Water/Waves assets on disk).
	UGerstnerWaterWaves* RuntimeWaves = nullptr;
	if (OceanActor)
	{
		if (const UWaterWavesBase* CurrentWaves = OceanComp->GetWaterWaves())
		{
			if (const UGerstnerWaterWaves* ExistingGerstner = Cast<UGerstnerWaterWaves>(CurrentWaves))
			{
				if (ExistingGerstner->GetOuter() == OceanActor || ExistingGerstner->HasAnyFlags(RF_Transient))
				{
					RuntimeWaves = const_cast<UGerstnerWaterWaves*>(ExistingGerstner);
				}
			}
		}

		if (!RuntimeWaves)
		{
			RuntimeWaves = NewObject<UGerstnerWaterWaves>(OceanActor, TEXT("BeneathRuntimeGerstnerWaves"), RF_Transient);
			RuntimeWaves->GerstnerWaveGenerator = NewObject<UGerstnerWaterWaveGeneratorSimple>(RuntimeWaves, TEXT("BeneathRuntimeWaveGen"), RF_Transient);
		}
	}

	if (!RuntimeWaves)
	{
		return false;
	}

	UGerstnerWaterWaveGeneratorSimple* SimpleGen = Cast<UGerstnerWaterWaveGeneratorSimple>(RuntimeWaves->GerstnerWaveGenerator);
	if (!SimpleGen)
	{
		SimpleGen = NewObject<UGerstnerWaterWaveGeneratorSimple>(RuntimeWaves, TEXT("BeneathRuntimeWaveGen"), RF_Transient);
		RuntimeWaves->GerstnerWaveGenerator = SimpleGen;
	}

	SimpleGen->NumWaves = Spec.NumWaves;
	SimpleGen->Seed = 4217;
	SimpleGen->Randomness = 0.35f;
	SimpleGen->MinWavelength = Spec.MinWavelengthCm;
	SimpleGen->MaxWavelength = Spec.MaxWavelengthCm;
	SimpleGen->WavelengthFalloff = 2.0f;
	SimpleGen->MinAmplitude = Spec.MinAmplitudeCm * AmpScale;
	SimpleGen->MaxAmplitude = Spec.MaxAmplitudeCm * AmpScale;
	SimpleGen->AmplitudeFalloff = 2.0f;
	SimpleGen->WindAngleDeg = Params.WindDirectionDeg;
	SimpleGen->DirectionAngularSpreadDeg = Spec.AngularSpreadDeg;
	SimpleGen->SmallWaveSteepness = FMath::Clamp(Spec.SmallSteepness * SteepScale, 0.05f, 0.92f);
	SimpleGen->LargeWaveSteepness = FMath::Clamp(Spec.LargeSteepness * SteepScale, 0.05f, 0.85f);
	SimpleGen->SteepnessFalloff = 1.0f;

	BeneathOceanDetail::TriggerRecomputeWaves(RuntimeWaves);
	BeneathOceanDetail::AttachWavesToOcean(OceanActor, OceanComp, RuntimeWaves);
	return true;
}

float FOceanWaveSampler::GetWaterTimeSeconds(const UWorld* World)
{
	if (!World)
	{
		return 0.0f;
	}

	if (UWaterSubsystem* WaterSubsystem = UWaterSubsystem::GetWaterSubsystem(World))
	{
		const float T = WaterSubsystem->GetWaterTimeSeconds();
		if (FMath::IsFinite(T))
		{
			return T;
		}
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
	FOceanWaveParams DefaultParams;
	DefaultParams.WaveHeightScale = FallbackSwellScale;
	return SampleSurfaceHeight(World, WorldLocation, DefaultParams);
}

FOceanWaveSampler::FSampleResult FOceanWaveSampler::SampleSurfaceHeight(const UWorld* World, const FVector& WorldLocation, const FOceanWaveParams& Params)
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

		Result.SurfaceZ = BaseZ + EvaluateFallbackSwellZ(WorldLocation, WaterTime, Params);
		Result.bFromWaterPlugin = false;
		return Result;
	}

	Result.SurfaceZ = EvaluateFallbackSwellZ(WorldLocation, World->GetTimeSeconds(), Params);
	Result.bFromWaterPlugin = false;
	return Result;
}

float FOceanWaveSampler::EvaluateFallbackSwellZ(const FVector& WorldLocation, float TimeSeconds, const FOceanWaveParams& Params)
{
	const FSeaStateSpec Spec = GetSeaStateSpec(Params.SeaState);
	const float AmpScale = FMath::Clamp(Params.WaveHeightScale, 0.15f, 3.0f) * (Spec.ApproxSigHeightM / 1.65f);
	const float WindRad = FMath::DegreesToRadians(Params.WindDirectionDeg);

	struct FWaveBand
	{
		float AngleOffsetDeg;
		float WavelengthCm;
		float AmplitudeCm;
		float SpeedScale;
	};

	static constexpr FWaveBand Bands[4] = {
		{   0.0f, 7200.0f, 62.0f, 1.00f },
		{  24.0f, 4300.0f, 36.0f, 1.12f },
		{ -32.0f, 2500.0f, 19.0f, 1.24f },
		{  15.0f, 1450.0f, 10.0f, 1.38f }
	};

	float TotalZ = 0.0f;
	for (const FWaveBand& Band : Bands)
	{
		const float DirAngle = WindRad + FMath::DegreesToRadians(Band.AngleOffsetDeg);
		const float DirX = FMath::Cos(DirAngle);
		const float DirY = FMath::Sin(DirAngle);
		const float K = TWO_PI / Band.WavelengthCm;
		const float Omega = FMath::Sqrt(981.0f * K) * Band.SpeedScale;
		const float Phase = K * (DirX * WorldLocation.X + DirY * WorldLocation.Y) - Omega * TimeSeconds;
		TotalZ += FMath::Sin(Phase) * Band.AmplitudeCm;
	}

	return TotalZ * AmpScale;
}
