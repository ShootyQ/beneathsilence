#include "Ocean/ShelfLife.h"
#include "Ocean/SeabedQuery.h"
#include "Engine/TargetPoint.h"

#include "Components/DirectionalLightComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/SceneComponent.h"
#include "Engine/StaticMesh.h"
#include "Engine/StaticMeshActor.h"
#include "Engine/HitResult.h"
#include "Engine/World.h"
#include "Math/RotationMatrix.h"
#include "EngineUtils.h"
#include "CollisionQueryParams.h"
#include "GameFramework/PlayerController.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Ship/ResearchShip.h"
#include "Submarine/SubmarinePawn.h"

namespace
{
	struct FSpecies
	{
		int32 Groups, Count;
		float LengthMin, LengthMax, Speed, AltMin, AltMax, Radius, Spread;
	};
	// cm and seconds, normalized against the imported mesh's measured length.
	const FSpecies Species[] = {
		{8, 34, 28, 36, 230, 380, 850, 1200, 500},
		{6, 22, 22, 29, 180, 320, 750, 1050, 370},
		{12, 5, 13, 18, 65, 130, 240, 220, 95},
		{16, 2, 20, 26, 110, 200, 390, 520, 100},
		{14, 2, 11, 16, 55, 85, 155, 250, 60},
		{10, 1, 36, 46, 65, 150, 350, 380, 0},
		{3, 1, 165, 235, 230, 490, 900, 2100, 0},
		{4, 3, 80, 135, 160, 350, 700, 1200, 270}
	};
	constexpr int32 SpeciesCount = UE_ARRAY_COUNT(Species);
	// Shelf region centers. Actual floor height is queried, never assumed.
	const FVector Habitats[] = {
		{-1800,-1800,0}, {1800,-1800,0}, {-1800,1800,0}, {1800,1800,0},
		{-8000,-7200,0}, {-13000,2400,0}, {6700,-5000,0}, {10000,6800,0},
		{-3800,11000,0}, {1300,-15500,0}, {15500,-10500,0}, {-15200,-13500,0}
	};
	constexpr int32 HabitatCount = UE_ARRAY_COUNT(Habitats);
	float MoodLight(const AResearchShip* Ship)
	{
		if (!Ship) return 1.0f;
		switch (Ship->GetOceanMood())
		{
		case EOceanMoodPreset::GoldenMorning: return 0.85f;
		case EOceanMoodPreset::TropicalNoon: return 1.0f;
		case EOceanMoodPreset::DramaticSunset: return 0.35f;
		case EOceanMoodPreset::HeavyStormFog: return 0.12f;
		case EOceanMoodPreset::MoonlitNight: return 0.0f;
		default: return 1.0f;
		}
	}
}

AShelfLife::AShelfLife()
{
	PrimaryActorTick.bCanEverTick = true;
	PrimaryActorTick.TickInterval = 0.0f;
	SceneRoot = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	SetRootComponent(SceneRoot);
	FishDaylight = CreateDefaultSubobject<UDirectionalLightComponent>(TEXT("FishDaylight"));
	FishDaylight->SetupAttachment(SceneRoot);
	FishDaylight->SetMobility(EComponentMobility::Movable);
	FishDaylight->SetRelativeRotation(FRotator(-62, -45, 0));
	FishDaylight->SetLightColor(FLinearColor(0.84f, 0.95f, 1.0f));
	FishDaylight->SetIntensity(0.0f);
	FishDaylight->SetCastShadows(false);
	FishDaylight->SetVolumetricScatteringIntensity(0.0f);
	FishDaylight->LightingChannels.bChannel0 = false;
	FishDaylight->LightingChannels.bChannel1 = false;
	FishDaylight->LightingChannels.bChannel2 = true;
	FishDaylight->bAtmosphereSunLight = false;
	FishDaylight->SetForwardShadingPriority(0);
}

bool AShelfLife::FloorHeight(const FVector& At, float& Z) const
{
	return BeneathSeabed::Sample(Floors,At,Z);
}

void AShelfLife::BeginPlay()
{
	Super::BeginPlay();
	BeneathSeabed::Gather(GetWorld(),Floors);
	if (Floors.IsEmpty())
	{
		UE_LOG(LogTemp,Warning,TEXT("ShelfLife: no tagged seabed; install Phase 3 or 5.1."));
		SetActorTickEnabled(false);
		return;
	}
	for (TActorIterator<ATargetPoint> It(GetWorld()); It; ++It)
		if (It->ActorHasTag(TEXT("BeneathReefHabitat")))
			HabitatCenters.Add(It->GetActorLocation());
	if (HabitatCenters.IsEmpty())
		HabitatCenters.Append(Habitats,HabitatCount);
	BuildSchools();
	BuildRays();
	Simulate(0,FVector::ZeroVector,false);
}

void AShelfLife::BuildSchools()
{
	FRandomStream Rng(44771);
	Batches.SetNum(SpeciesCount);
	BatchTransforms.SetNum(SpeciesCount);
	MeshYawOffsets.SetNumZeroed(SpeciesCount);
	for (int32 S=0; S<SpeciesCount; ++S)
	{
		if (!FishMeshes.IsValidIndex(S) || !FishMeshes[S]) continue;
		UStaticMesh* Mesh=FishMeshes[S].Get();
		UInstancedStaticMeshComponent* Batch=NewObject<UInstancedStaticMeshComponent>(this);
		AddInstanceComponent(Batch);
		Batch->SetupAttachment(SceneRoot);
		Batch->SetMobility(EComponentMobility::Movable);
		Batch->SetStaticMesh(Mesh);
		Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Batch->SetGenerateOverlapEvents(false);
		Batch->SetCastShadow(false);
		Batch->SetLightingChannels(true,false,true);
		Batch->SetCullDistances(9000,14000);
		Batch->RegisterComponent();
		Batches[S]=Batch;
		const FVector Size=Mesh->GetBoundingBox().GetSize();
		const float Length=FMath::Max(1.0f, static_cast<float>(FMath::Max(Size.X,Size.Y)));
		// Existing fish are authored with nose toward glTF -Z. The import
		// may map that to UE -Y; infer dominant horizontal axis.
		MeshYawOffsets[S]=Size.Y>Size.X ? 90.0f : 0.0f;
		const FSpecies& C=Species[S];
		for (int32 G=0; G<C.Groups; ++G)
		{
			FSchool School;
			School.Species=S;
			const int32 HomeIndex=(G*3+S*5)%HabitatCenters.Num();
			School.Home=HabitatCenters[HomeIndex]+FVector(Rng.FRandRange(-750,750),Rng.FRandRange(-750,750),0);
			School.Angle=Rng.FRandRange(0,TWO_PI);
			School.Radius=C.Radius*Rng.FRandRange(.75f,1.2f);
			School.Speed=C.Speed*Rng.FRandRange(.8f,1.15f);
			School.Altitude=Rng.FRandRange(C.AltMin,C.AltMax);
			School.Center=School.Home;
			float Z=0;
			if (!FloorHeight(School.Home,Z) || Z>-400 || Z<-6500) continue;
			School.Center.Z=FMath::Min(-260.0f,Z+School.Altitude);
			for (int32 I=0; I<C.Count; ++I)
			{
				FFish Fish;
				const float A=Rng.FRandRange(0,TWO_PI);
				const float R=C.Spread*FMath::Sqrt(Rng.FRand());
				Fish.Offset=FVector(FMath::Cos(A)*R,FMath::Sin(A)*R,Rng.FRandRange(-C.Spread*.30f,C.Spread*.30f));
				Fish.Phase=Rng.FRandRange(0,TWO_PI);
				Fish.Scale=Rng.FRandRange(C.LengthMin,C.LengthMax)/Length;
				School.Fish.Add(Fish);
				BatchTransforms[S].Add(FTransform(FRotator::ZeroRotator,School.Center,FVector(Fish.Scale)));
				Batch->AddInstance(BatchTransforms[S].Last(),true);
			}
			Schools.Add(MoveTemp(School));
		}
	}
	int32 Count=0;
	for (const auto& Batch : BatchTransforms) Count+=Batch.Num();
	UE_LOG(LogTemp,Display,TEXT("ShelfLife: %d swimming fish in %d schools and patrols."),Count,Schools.Num());
}

void AShelfLife::BuildRays()
{
	if (!SunRayMaterial) return;
	UStaticMesh* Plane=LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Plane.Plane"));
	if (!Plane) return;
	Rays=NewObject<UInstancedStaticMeshComponent>(this);
	AddInstanceComponent(Rays);
	Rays->SetupAttachment(SceneRoot);
	Rays->SetMobility(EComponentMobility::Movable);
	Rays->SetStaticMesh(Plane);
	Rays->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Rays->SetCastShadow(false);
	Rays->SetCullDistances(6500,9500);
	Rays->RegisterComponent();
	RayMID=Rays->CreateDynamicMaterialInstance(0,SunRayMaterial.Get());
	FRandomStream Rng(6029);
	// Crossed feathered light sheets, world-anchored. Not real fog lights;
	// additive intensity is bounded and disabled above water and at night.
	for (int32 H=0;H<HabitatCenters.Num();++H)
	{
		for (int32 I=0; I<(H<4?5:3); ++I)
		{
			const FVector Top=HabitatCenters[H]+FVector(Rng.FRandRange(-1300,1300),Rng.FRandRange(-1300,1300),-140);
			FVector Bottom=Top+FVector(420,-280,-2000);
			float Z=0;
			if (!FloorHeight(Bottom,Z) || Z>-450 || Z<-4500) continue;
			Bottom.Z=Z+80;
			const FVector D=Bottom-Top;
			const FVector Axis=D.GetSafeNormal();
			const float Length=static_cast<float>(D.Size());
			const float Width=Rng.FRandRange(170,410);
			for (int32 Side=0;Side<2;++Side)
			{
				const FVector Ref=Side==0?FVector(1,0,0):FVector(0,1,0);
				const FVector Right=(Ref-Axis*FVector::DotProduct(Ref,Axis)).GetSafeNormal();
				const FQuat Rot=FRotationMatrix::MakeFromXY(Right,Axis).ToQuat();
				Rays->AddInstance(FTransform(Rot,(Top+Bottom)*.5,FVector(Width/100.0f,Length/100.0f,1)),true);
			}
		}
	}
	Rays->SetVisibility(false);
}

void AShelfLife::Simulate(float Dt, const FVector& Observer, bool bSubmerged)
{
	SimTime+=Dt;
	TArray<FVector> Predators;
	for (const FSchool& Group : Schools)
		if (Group.Species>=6) Predators.Add(Group.Center);
	int32 WriteIndex[SpeciesCount]={};
	for (FSchool& Group : Schools)
	{
		const FSpecies& C=Species[Group.Species];
		Group.Angle=FMath::Fmod(Group.Angle+Dt*Group.Speed/FMath::Max(Group.Radius,100.0f),static_cast<float>(TWO_PI));
		const float Angle=Group.Angle;
		const FVector Tangent(-FMath::Sin(Angle),FMath::Cos(Angle),0);
		FVector Target=Group.Home+FVector(FMath::Cos(Angle)*Group.Radius,FMath::Sin(Angle)*Group.Radius*.75f,0);
		FVector Avoid=FVector::ZeroVector;
		if (Group.Species<6)
		{
			if (bSubmerged)
			{
				const FVector Delta=Group.Center-Observer;
				const double Dist=Delta.Size();
				if (Dist<850 && Dist>1)
					Avoid+=Delta.GetSafeNormal2D()*((850-Dist)*.65);
			}
			for (const FVector& P : Predators)
			{
				const FVector Delta=Group.Center-P;
				const double Dist=Delta.Size();
				if (Dist<700 && Dist>1) Avoid+=Delta.GetSafeNormal2D()*((700-Dist)*.7);
			}
		}
		Group.Avoid=FMath::VInterpTo(Group.Avoid,Avoid.GetClampedToMaxSize(650),Dt,1.5f);
		Target+=Group.Avoid;
		float Ground=static_cast<float>(Group.Center.Z)-Group.Altitude;
		if (FloorHeight(Target,Ground) && Ground < -300 && Ground > -7500)
		{
			Target.Z=FMath::Min(-260.0f,Ground+Group.Altitude+FMath::Sin(SimTime*.48f+Angle)*35.0f);
			Group.Center=Dt>0?FMath::VInterpTo(Group.Center,Target,Dt,3.0f):Target;
			Group.Center.Z=FMath::Clamp(Group.Center.Z,FMath::Min(static_cast<double>(Ground+65.0f),-200.0),-200.0);
		}
		if (Ground>-300 || Ground<-7500) Ground=static_cast<float>(Group.Center.Z)-Group.Altitude;
		const FRotator Swim=Tangent.Rotation();
		for (const FFish& Fish : Group.Fish)
		{
			const float Wiggle=FMath::Sin(SimTime*(Group.Species>=6?3.5f:6.2f)+Fish.Phase);
			FVector P=Group.Center+Swim.RotateVector(Fish.Offset+FVector(0,Wiggle*C.LengthMax*.075f,FMath::Sin(SimTime+Fish.Phase)*15));
			float LocalGround=Ground;
			// Near-bottom species sample per individual; open-water schools
			// have generous altitude and share their center sample.
			if (Group.Species>=2 && Group.Species<=5) FloorHeight(P,LocalGround);
			if (LocalGround > -220) { P=Group.Center; LocalGround=static_cast<float>(Group.Center.Z)-Group.Altitude; }
			P.Z=FMath::Clamp(P.Z,FMath::Min(static_cast<double>(LocalGround+45.0f),-170.0),-170.0);
			FRotator Rot=Swim;
			Rot.Yaw+=MeshYawOffsets[Group.Species]+Wiggle*(Group.Species>=6?3.0f:6.0f);
			Rot.Roll=Wiggle*2.5f;
			BatchTransforms[Group.Species][WriteIndex[Group.Species]++]=FTransform(Rot,P,FVector(Fish.Scale));
		}
	}
	for (int32 S=0; S<SpeciesCount; ++S)
		if (Batches[S] && BatchTransforms[S].Num()>0)
			Batches[S]->BatchUpdateInstancesTransforms(0,BatchTransforms[S],true,true,true);
}

void AShelfLife::UpdateLight(float Daylight, float Depth, bool bSubmerged)
{
	const float Fade=1.0f-FMath::SmoothStep(22.0f,48.0f,Depth);
	const float Immersion=FMath::SmoothStep(0.3f,2.0f,Depth);
	const float Strength=FMath::Clamp(RayStrength,0.0f,0.25f)*Daylight*Fade*Immersion*(0.95f+0.05f*FMath::Sin(SimTime*.72f));
	if (RayMID)
	{
		RayMID->SetScalarParameterValue(TEXT("RayStrength"),Strength);
		Rays->SetVisibility(bSubmerged && Strength>.002f);
	}
	if (FishDaylight)
		FishDaylight->SetIntensity(bSubmerged ? 10.0f*Daylight*Fade*Immersion : 0.0f);
}

void AShelfLife::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	const APlayerController* PC=GetWorld()->GetFirstPlayerController();
	const APawn* Pawn=PC?PC->GetPawn():nullptr;
	const ASubmarinePawn* Sub=Cast<ASubmarinePawn>(Pawn);
	const AResearchShip* Ship=Sub?Sub->GetMotherShip():Cast<AResearchShip>(Pawn);
	const float Depth=Sub?Sub->GetDepthMeters():0.0f;
	const bool bSubmerged=Sub && Depth>.35f;
	UpdateLight(MoodLight(Ship),Depth,bSubmerged);
	Accumulator+=FMath::Min(DeltaSeconds,.12f);
	if (Accumulator>=.05f)
	{
		const float Dt=FMath::Min(Accumulator,.10f);
		Accumulator=0.0f;
		Simulate(Dt,Pawn?Pawn->GetActorLocation():FVector::ZeroVector,bSubmerged);
	}
}
