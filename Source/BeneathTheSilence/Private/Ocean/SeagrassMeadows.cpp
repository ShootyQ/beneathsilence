#include "Ocean/SeagrassMeadows.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
#include "Components/HierarchicalInstancedStaticMeshComponent.h"
#include "Components/SceneComponent.h"
#include "Engine/StaticMesh.h"
#include "Engine/TargetPoint.h"
#include "Engine/World.h"
#include "EngineUtils.h"
#include "HAL/IConsoleManager.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Math/RotationMatrix.h"

namespace
{
	TAutoConsoleVariable<float> CVarSeagrassSway(
		TEXT("bts.SeagrassSway"),
		1.0f,
		TEXT("Seagrass GPU current sway multiplier: 0 off, 1 normal, 3 exaggerated test."));

	// Target heights (cm) for [0]=green, [1]=red, [2]=teal (fallback 95cm for any extra species).
	constexpr float DefaultHeightsCm[] = { 112.f, 94.f, 88.f };

	FIntPoint GridCell(const FVector& P)
	{
		return FIntPoint(FMath::FloorToInt(P.X / 140.0), FMath::FloorToInt(P.Y / 140.0));
	}

	struct FTuftPoint
	{
		FVector2D Pos;
		float Radius;
	};

	bool SampleSandWithNormal(const BeneathSeabed::FTiles& Floors, const FVector& P, float& OutZ, FVector& OutNormal)
	{
		if (!BeneathSeabed::Sample(Floors, P, OutZ))
		{
			return false;
		}
		constexpr float Step = 45.f;
		float Zx = OutZ;
		float Zy = OutZ;
		const bool bHitX = BeneathSeabed::Sample(Floors, FVector(P.X + Step, P.Y, P.Z), Zx);
		const bool bHitY = BeneathSeabed::Sample(Floors, FVector(P.X, P.Y + Step, P.Z), Zy);
		if (!bHitX || !bHitY)
		{
			OutNormal = FVector::UpVector;
			return true;
		}
		const FVector Tx(Step, 0.0, static_cast<double>(Zx - OutZ));
		const FVector Ty(0.0, Step, static_cast<double>(Zy - OutZ));
		OutNormal = FVector::CrossProduct(Tx, Ty).GetSafeNormal();
		if (OutNormal.Z < 0.0)
		{
			OutNormal *= -1.0;
		}
		if (OutNormal.IsNearlyZero())
		{
			OutNormal = FVector::UpVector;
		}
		return true;
	}
}

ASeagrassMeadows::ASeagrassMeadows()
{
	PrimaryActorTick.bCanEverTick = true;
	PrimaryActorTick.TickInterval = 0.1f;
	SceneRoot = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	SetRootComponent(SceneRoot);
}

void ASeagrassMeadows::BeginPlay()
{
	Super::BeginPlay();

	const int32 SpeciesCount = GrassMeshes.Num();
	if (SpeciesCount <= 0)
	{
		UE_LOG(LogTemp, Warning, TEXT("Seagrass: no GrassMeshes assigned. Run Tools/UE5/setup_seagrass.py."));
		SetActorTickEnabled(false);
		return;
	}

	BeneathSeabed::FTiles Floors;
	BeneathSeabed::Gather(GetWorld(), Floors);
	BeneathGeology::FSolids Rocks;
	BeneathGeology::Gather(GetWorld(), Rocks);

	if (Floors.IsEmpty())
	{
		UE_LOG(LogTemp, Warning, TEXT("Seagrass: no seabed tiles (BeneathSeabed) found."));
		SetActorTickEnabled(false);
		return;
	}

	TArray<FBox> Bounds;
	Bounds.SetNum(SpeciesCount);
	TArray<int32> ValidSpecies;
	for (int32 S = 0; S < SpeciesCount; ++S)
	{
		if (GrassMeshes[S])
		{
			Bounds[S] = GrassMeshes[S]->GetBoundingBox();
			ValidSpecies.Add(S);
		}
	}
	if (ValidSpecies.IsEmpty())
	{
		UE_LOG(LogTemp, Warning, TEXT("Seagrass: all GrassMeshes slots are null."));
		SetActorTickEnabled(false);
		return;
	}

	// Recover the survey basis from the archipelago floor tiles to keep the ship lane,
	// Blue Hole mouth, and Labyrinth channel clear (matching ACoralColonies).
	FVector C11 = FVector::ZeroVector, C21 = FVector::ZeroVector, C12 = FVector::ZeroVector;
	bool bH11 = false, bH21 = false, bH12 = false;
	for (const auto& Weak : Floors)
	{
		const UStaticMeshComponent* Floor = Weak.Get();
		if (!Floor || !Floor->GetStaticMesh())
		{
			continue;
		}
		const FString Name = Floor->GetStaticMesh()->GetName();
		if (Name.Contains(TEXT("Archipelago_1_1"))) { C11 = Floor->Bounds.Origin; bH11 = true; }
		else if (Name.Contains(TEXT("Archipelago_2_1"))) { C21 = Floor->Bounds.Origin; bH21 = true; }
		else if (Name.Contains(TEXT("Archipelago_1_2"))) { C12 = Floor->Bounds.Origin; bH12 = true; }
	}
	FVector East = C21 - C11;
	FVector North = C12 - C11;
	East.Z = 0.0;
	North.Z = 0.0;
	East.Normalize();
	North.Normalize();
	const bool bSurvey = bH11 && bH21 && bH12 && !East.IsNearlyZero() && !North.IsNearlyZero();

	auto ProtectedLane = [&](const FVector& P) -> bool
	{
		if (!bSurvey)
		{
			return false;
		}
		const double X = 505.0 + FVector::DotProduct(P, East) * 0.01;
		const double Y = 500.0 + FVector::DotProduct(P, North) * 0.01;
		return (X > 457.0 && X < 568.0 && FMath::Abs(Y - 500.0) < 20.0)
			|| FMath::Square(X - 710.0) + FMath::Square(Y - 250.0) < FMath::Square(47.0)
			|| (Y > 195.0 && Y < 365.0 && FMath::Abs(X - (500.0 + 28.0 * FMath::Sin((Y - 230.0) / 55.0))) < 14.0);
	};

	const float ShallowZ = FMath::Max(MinDepthCm, MaxDepthCm);
	const float DeepZ = FMath::Min(MinDepthCm, MaxDepthCm);
	const int32 Budget = FMath::Clamp(MaxInstances, 100, 20000);
	const float Density = FMath::Clamp(MeadowDensity, 0.25f, 3.5f);

	FRandomStream Rng(842917);
	TMap<FIntPoint, TArray<FTuftPoint>> Occupied;
	TArray<TArray<FTransform>> Transforms;
	Transforms.SetNum(SpeciesCount);
	TArray<TArray<float>> RootZs;
	RootZs.SetNum(SpeciesCount);
	int32 Total = 0;
	int32 PatchCount = 0;

	auto PickSpecies = [&](int32 Dominant) -> int32
	{
		if (Rng.FRand() < 0.72f && GrassMeshes.IsValidIndex(Dominant) && GrassMeshes[Dominant])
		{
			return Dominant;
		}
		// Slight preference for green eelgrass (index 0) when mixing.
		if (ValidSpecies.Num() >= 3 && Rng.FRand() < 0.45f)
		{
			return ValidSpecies[0];
		}
		return ValidSpecies[Rng.RandRange(0, ValidSpecies.Num() - 1)];
	};

	auto TryPlace = [&](int32 Species, const FVector& CandidateXY) -> bool
	{
		if (Total >= Budget || !GrassMeshes.IsValidIndex(Species) || !GrassMeshes[Species])
		{
			return false;
		}
		if (FVector2D(CandidateXY.X, CandidateXY.Y).SizeSquared() < 3000.0 * 3000.0)
		{
			return false;
		}
		if (ProtectedLane(CandidateXY))
		{
			return false;
		}

		float SandZ = 0.f;
		FVector SandNormal = FVector::UpVector;
		if (!SampleSandWithNormal(Floors, CandidateXY, SandZ, SandNormal))
		{
			return false;
		}
		if (SandZ > ShallowZ || SandZ < DeepZ)
		{
			return false;
		}
		// Only root on gentle sandy flats/slopes, never vertical cliff walls.
		if (SandNormal.Z < 0.72)
		{
			return false;
		}

		const FVector P(CandidateXY.X, CandidateXY.Y, static_cast<double>(SandZ));
		if (BeneathGeology::OverlapsBounds(Rocks, P, FVector(45.0, 45.0, 65.0)))
		{
			return false;
		}

		const FVector Size = Bounds[Species].GetSize();
		const double MeshHeight = FMath::Max(Size.Z, 0.01);
		const float BaseHeight = (Species < static_cast<int32>(UE_ARRAY_COUNT(DefaultHeightsCm)))
			? DefaultHeightsCm[Species]
			: 95.f;
		// Slightly taller in deeper calm sand, shorter right near the surge shallows.
		const float DepthFactor = FMath::Lerp(0.86f, 1.16f, FMath::Clamp((-SandZ - 250.f) / 1400.f, 0.f, 1.f));
		// Organic size spread from small accent clumps (0.72x) up to dramatic 2x tall stands (2.05x).
		const float SizeSpread = FMath::Lerp(0.72f, 2.05f, FMath::Pow(Rng.FRand(), 1.25f));
		const float TargetHeight = BaseHeight * DepthFactor * SizeSpread;
		const double UniformScale = static_cast<double>(TargetHeight) / MeshHeight;
		const double ScaleXY = UniformScale * Rng.FRandRange(0.86f, 1.16f);
		const double ScaleZ = UniformScale * Rng.FRandRange(0.88f, 1.14f);

		const float Radius = FMath::Clamp(static_cast<float>(FMath::Max(Size.X, Size.Y) * ScaleXY * 0.30), 22.f, 82.f);
		const FIntPoint Key = GridCell(P);
		const FVector2D P2(P.X, P.Y);
		for (int32 dx = -1; dx <= 1; ++dx)
		{
			for (int32 dy = -1; dy <= 1; ++dy)
			{
				if (const auto* Near = Occupied.Find(Key + FIntPoint(dx, dy)))
				{
					for (const FTuftPoint& Other : *Near)
					{
						if (FVector2D::DistSquared(P2, Other.Pos) < FMath::Square((Radius + Other.Radius) * 0.65f))
						{
							return false;
						}
					}
				}
			}
		}

		// Seagrass is buoyant: mostly vertical with a subtle tilt toward the sand slope.
		const FVector GrowthAxis = FMath::Lerp(FVector::UpVector, SandNormal, 0.35).GetSafeNormal();
		const FQuat Rotation = FRotationMatrix::MakeFromZ(GrowthAxis).ToQuat()
			* FQuat(FVector::UpVector, Rng.FRandRange(0.0f, static_cast<float>(TWO_PI)));

		const FVector LocalBase(
			Bounds[Species].GetCenter().X * ScaleXY,
			Bounds[Species].GetCenter().Y * ScaleXY,
			Bounds[Species].Min.Z * ScaleZ);
		// Root 8cm into the sand so blades never float over gentle sand ripples.
		const FVector Origin = P - Rotation.RotateVector(LocalBase) - GrowthAxis * 8.0;

		Transforms[Species].Add(FTransform(Rotation, Origin, FVector(ScaleXY, ScaleXY, ScaleZ)));
		RootZs[Species].Add(SandZ);
		Occupied.FindOrAdd(Key).Add({ P2, Radius });
		++Total;
		return true;
	};

	// 1. Lush clustered meadows around shallow reef habitat markers (~55% of budget).
	const int32 HabitatBudget = FMath::RoundToInt(Budget * 0.55f);
	TArray<FVector> Habitats;
	for (TActorIterator<ATargetPoint> It(GetWorld()); It; ++It)
	{
		if (It->ActorHasTag(TEXT("BeneathReefHabitat")))
		{
			Habitats.Add(It->GetActorLocation());
		}
	}
	Habitats.Sort([](const FVector& A, const FVector& B) { return A.SizeSquared2D() < B.SizeSquared2D(); });

	for (const FVector& Home : Habitats)
	{
		if (Total >= HabitatBudget)
		{
			break;
		}
		const int32 PatchesPerHabitat = FMath::Clamp(FMath::RoundToInt(8.f * Density), 3, 20);
		for (int32 Patch = 0; Patch < PatchesPerHabitat && Total < HabitatBudget; ++Patch)
		{
			const float Theta = Rng.FRandRange(0.f, static_cast<float>(TWO_PI));
			const float Dist = Rng.FRandRange(280.f, 1750.f);
			const FVector Center = Home + FVector(FMath::Cos(Theta) * Dist, FMath::Sin(Theta) * Dist, 0.0);

			// Elongate patches along an organic drift axis.
			const float DriftAngle = Rng.FRandRange(0.f, static_cast<float>(TWO_PI));
			const FVector2D AxisA(FMath::Cos(DriftAngle), FMath::Sin(DriftAngle));
			const FVector2D AxisB(-AxisA.Y, AxisA.X);
			const float MajorR = Rng.FRandRange(260.f, 520.f);
			const float MinorR = Rng.FRandRange(140.f, 300.f);

			// Weight green eelgrass as the most common meadow base, with teal and red beds mixed in.
			const float Roll = Rng.FRand();
			const int32 Dominant = (ValidSpecies.Num() >= 3)
				? (Roll < 0.50f ? ValidSpecies[0] : (Roll < 0.78f ? ValidSpecies[2] : ValidSpecies[1]))
				: ValidSpecies[Rng.RandRange(0, ValidSpecies.Num() - 1)];

			const int32 Target = FMath::Clamp(FMath::RoundToInt(24.f * Density), 8, 72);
			int32 Made = 0;
			for (int32 Try = 0; Try < Target * 4 && Made < Target && Total < HabitatBudget; ++Try)
			{
				const float A = Rng.FRandRange(0.f, static_cast<float>(TWO_PI));
				const float R = FMath::Sqrt(Rng.FRand());
				const FVector2D Offset = AxisA * (FMath::Cos(A) * R * MajorR) + AxisB * (FMath::Sin(A) * R * MinorR);
				const FVector Candidate(Center.X + Offset.X, Center.Y + Offset.Y, 0.0);
				if (TryPlace(PickSpecies(Dominant), Candidate))
				{
					++Made;
				}
			}
			if (Made > 0)
			{
				++PatchCount;
			}
		}
	}

	// 2. Sandy reef-edge aprons around shallow rock formations (remaining ~45% of budget).
	Rocks.RemoveAll([](const auto& W) { return !W.IsValid(); });
	Rocks.Sort([](const auto& A, const auto& B)
	{
		const double DA = A.Get()->Bounds.Origin.SizeSquared2D();
		const double DB = B.Get()->Bounds.Origin.SizeSquared2D();
		if (DA != DB)
		{
			return DA < DB;
		}
		return A.Get()->GetOwner()->GetName() < B.Get()->GetOwner()->GetName();
	});

	for (const auto& Weak : Rocks)
	{
		if (Total >= Budget)
		{
			break;
		}
		UStaticMeshComponent* Rock = Weak.Get();
		if (!Rock)
		{
			continue;
		}
		const FBox Box = Rock->Bounds.GetBox();
		if (Box.Max.Z < DeepZ || Box.Min.Z > ShallowZ)
		{
			continue;
		}
		const FVector Center = Box.GetCenter();
		const FVector Extent = Box.GetExtent();
		const double BaseRadius = FMath::Max(Extent.X, Extent.Y);
		if (BaseRadius < 80.0)
		{
			continue;
		}

		// Prioritize rocks near the starter reefs, tapering gently further out.
		const double DistFromOrigin = Center.Size2D();
		const float DistWeight = FMath::Lerp(1.35f, 0.45f, FMath::Clamp(static_cast<float>(DistFromOrigin / 32000.0), 0.f, 1.f));
		const int32 Target = FMath::Clamp(FMath::RoundToInt(22.f * Density * DistWeight), 6, 72);

		const float Roll = Rng.FRand();
		const int32 Dominant = (ValidSpecies.Num() >= 3)
			? (Roll < 0.46f ? ValidSpecies[0] : (Roll < 0.76f ? ValidSpecies[2] : ValidSpecies[1]))
			: ValidSpecies[Rng.RandRange(0, ValidSpecies.Num() - 1)];

		// Pick 1–2 organic clumps along the rock's sand skirt rather than a rigid uniform ring.
		const int32 Clumps = Rng.RandRange(1, 2);
		int32 Made = 0;
		for (int32 C = 0; C < Clumps && Made < Target && Total < Budget; ++C)
		{
			const float BaseAngle = Rng.FRandRange(0.f, static_cast<float>(TWO_PI));
			const int32 ClumpTarget = FMath::Max(4, Target / Clumps);
			int32 ClumpMade = 0;
			for (int32 Try = 0; Try < ClumpTarget * 5 && ClumpMade < ClumpTarget && Total < Budget; ++Try)
			{
				const float Angle = BaseAngle + Rng.FRandRange(-0.95f, 0.95f);
				const float Margin = Rng.FRandRange(90.f, 540.f);
				const double RX = Extent.X + Margin;
				const double RY = Extent.Y + Margin;
				const FVector Candidate(Center.X + FMath::Cos(Angle) * RX, Center.Y + FMath::Sin(Angle) * RY, 0.0);
				if (TryPlace(PickSpecies(Dominant), Candidate))
				{
					++ClumpMade;
					++Made;
				}
			}
		}
		if (Made > 0)
		{
			++PatchCount;
		}
	}

	// Build one HISM batch per species with GPU WPO sway materials.
	Batches.SetNum(SpeciesCount);
	for (int32 S = 0; S < SpeciesCount; ++S)
	{
		if (Transforms[S].IsEmpty() || !GrassMeshes[S])
		{
			continue;
		}
		UHierarchicalInstancedStaticMeshComponent* Batch = NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
		AddInstanceComponent(Batch);
		Batch->SetupAttachment(SceneRoot);
		Batch->SetMobility(EComponentMobility::Movable);
		Batch->SetStaticMesh(GrassMeshes[S].Get());
		Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Batch->SetGenerateOverlapEvents(false);
		Batch->SetCanEverAffectNavigation(false);
		Batch->SetCastShadow(false);
		Batch->SetLightingChannels(true, false, true);
		Batch->SetCullDistances(FMath::RoundToInt(CullDistanceCm * 0.65f), CullDistanceCm);
		Batch->SetBoundsScale(1.5f);
		Batch->RegisterComponent();

		UMaterialInterface* MatToUse = (SwayMaterials.IsValidIndex(S) && SwayMaterials[S])
			? SwayMaterials[S].Get()
			: GrassMeshes[S]->GetMaterial(0);
		if (MatToUse)
		{
			if (UMaterialInstanceDynamic* MID = Batch->CreateDynamicMaterialInstance(0, MatToUse))
			{
				SwayMIDs.Add(MID);
			}
		}

		Batch->NumCustomDataFloats = 1;
		Batch->AddInstances(Transforms[S], false, true, false);
		for (int32 I = 0; I < RootZs[S].Num(); ++I)
		{
			Batch->SetCustomDataValue(I, 0, RootZs[S][I], I == RootZs[S].Num() - 1);
		}
		Batches[S] = Batch;
	}

	SetActorTickEnabled(!SwayMIDs.IsEmpty());
	UE_LOG(LogTemp, Display, TEXT("Seagrass: placed %d tufts across %d meadows/aprons (%d species batches, budget %d)."),
		Total, PatchCount, SwayMIDs.Num(), Budget);
}

void ASeagrassMeadows::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	const float Gain = FMath::Clamp(CVarSeagrassSway.GetValueOnGameThread(), 0.f, 3.f);
	if (!FMath::IsNearlyEqual(Gain, LastSwayGain))
	{
		for (const auto& MID : SwayMIDs)
		{
			if (MID)
			{
				MID->SetScalarParameterValue(TEXT("SwayGain"), Gain);
			}
		}
		LastSwayGain = Gain;
	}
}
