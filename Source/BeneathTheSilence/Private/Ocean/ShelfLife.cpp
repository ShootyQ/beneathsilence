#include "Ocean/ShelfLife.h"
#include "Ocean/DepthAtmosphere.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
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
#include "HAL/IConsoleManager.h"
#include "CollisionQueryParams.h"
#include "GameFramework/PlayerController.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Ship/ResearchShip.h"
#include "Submarine/SubmarinePawn.h"

namespace
{
	constexpr int32 DriftCount=7*7*7;
	TAutoConsoleVariable<float> CVarPlankton(TEXT("bts.Plankton"),1.f,
		TEXT("Suspended particle visibility, 0 off, 1 normal, 3 exaggerated test."));
	TAutoConsoleVariable<float> CVarFishFill(TEXT("bts.FishFill"),.32f,
		TEXT("Daylight bounce from reef fish albedo. 0 disables, .065 legacy, .32 default."));

	struct FSpecies
	{
		int32 Groups, Count;
		float LengthMin, LengthMax, Speed, AltMin, AltMax, Radius, Spread;
	};
	// cm and seconds, normalized against the imported mesh's measured length.
	const FSpecies Species[] = {
		{24, 48, 32, 48, 230, 380, 850, 1200, 550},
		{18, 36, 25, 40, 180, 320, 750, 1050, 460},
		{24, 6, 15, 25, 65, 130, 240, 220, 120},
		{24, 4, 23, 34, 110, 200, 390, 520, 180},
		{22, 3, 13, 21, 55, 85, 155, 250, 100},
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
	FishDaylight->SetLightColor(FLinearColor(0.94f, 0.99f, 1.0f));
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
	BeneathGeology::FSolids Rocks;
	BeneathGeology::Gather(GetWorld(),Rocks);
	RayRocks=Rocks;
	TArray<FVector> ReefHomes;
	for (const auto& Weak : Rocks)
	{
		const UStaticMeshComponent* Rock=Weak.Get();
		if (!Rock) continue;
		const FBox Box=Rock->Bounds.GetBox();
		if (Box.Max.Z<-3300 || Box.Min.Z>-300 || Box.GetSize().Size2D()<400) continue;
		FVector Home=Box.GetCenter();
		// Keep school homes outside solid bounds, on a reef flank.
		const FVector Out=Home.GetSafeNormal2D();
		Home+=Out*(Box.GetExtent().Size2D()+450);
		float Ground=0;
		if (FloorHeight(Home,Ground) && Ground<-450 && Ground>-4500)
			ReefHomes.Add(Home);
	}
	ReefHomes.Sort([](const FVector& A,const FVector& B){return A.SizeSquared2D()<B.SizeSquared2D();});
	for (const FVector& Home:ReefHomes)
	{
		if (FishReefHomes.Num()>=24) break;
		if (!FishReefHomes.ContainsByPredicate([&](const FVector& P){return FVector::DistSquared2D(P,Home)<FMath::Square(900.0);}))
			FishReefHomes.Add(Home);
	}
	BuildSchools();
	BuildRays();
	BuildMarineSnow();
	Simulate(0,FVector::ZeroVector,false);
	PreviousTransforms=BatchTransforms;
	DisplayTransforms=BatchTransforms;
	RenderFish(1.0f,FVector::ZeroVector,false);
}

void AShelfLife::BuildSchools()
{
	FRandomStream Rng(44771);
	Batches.SetNum(SpeciesCount);
	FishMIDs.SetNum(SpeciesCount);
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
		Batch->SetCanEverAffectNavigation(false);
		Batch->SetCastShadow(false);
		Batch->SetLightingChannels(true,false,true);
		Batch->SetCullDistances(9000,14000);
		Batch->SetBoundsScale(1.25f);
		Batch->RegisterComponent();
		Batches[S]=Batch;
		UMaterialInterface* FishBase=Mesh->GetMaterial(0);
		if (!bUseGpuFishBend && FishColorFallbacks.IsValidIndex(S) && FishColorFallbacks[S])
			FishBase=FishColorFallbacks[S].Get();
		UE_LOG(LogTemp,Display,TEXT("BTS583: Fish %s material %s"),*Mesh->GetName(),*GetNameSafe(FishBase));
		if (FishBase)
		{
			FishMIDs[S]=Batch->CreateDynamicMaterialInstance(0,FishBase);
			if (FishMIDs[S])
			{
				for (int32 Slot=1;Slot<Mesh->GetStaticMaterials().Num();++Slot)
					Batch->SetMaterial(Slot,FishMIDs[S].Get());
				FishMIDs[S]->SetScalarParameterValue(TEXT("FishColorFill"),0.0f);
			}
			UE_LOG(LogTemp,Display,TEXT("Fish visual %d: %s"),S,*FishBase->GetPathName());
		}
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
			const bool bLocal = S<6 && G<C.Groups*3/4 && !FishReefHomes.IsEmpty();
			const int32 LocalIndex=(G+S*3)%FMath::Max(1,FishReefHomes.Num());
			School.Home=(bLocal?FishReefHomes[LocalIndex]:HabitatCenters[HomeIndex])+FVector(Rng.FRandRange(-250,250),Rng.FRandRange(-250,250),0);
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
	if (!SunRayMaterial)
	{
		UE_LOG(LogTemp,Warning,TEXT("BTS583: Missing ray material. Run setup_underwater_visuals.py."));
		return;
	}
	UE_LOG(LogTemp,Display,TEXT("BTS583: Shafts %s"),*SunRayMaterial->GetName());
	UStaticMesh* Plane=LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Plane.Plane"));
	if (!Plane) return;
	Rays=NewObject<UInstancedStaticMeshComponent>(this);
	AddInstanceComponent(Rays);
	Rays->SetupAttachment(SceneRoot);
	Rays->SetMobility(EComponentMobility::Movable);
	Rays->SetStaticMesh(Plane);
	Rays->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Rays->SetCastShadow(false);
	Rays->SetCullDistances(11000,16000);
	Rays->RegisterComponent();
	RayMID=Rays->CreateDynamicMaterialInstance(0,SunRayMaterial.Get());
	// Fixed pool of crossed cards. Reposition only when the diver enters another
	// world-space grid cell; each shaft has a stable seeded location.
	for (int32 I=0;I<98;++I)
		Rays->AddInstance(FTransform(FQuat::Identity,FVector::ZeroVector,FVector::ZeroVector),true);
	Rays->SetVisibility(false);
}

void AShelfLife::UpdateRayField(const FVector& Observer, const FVector2D& Slope)
{
	if (!Rays) return;
	constexpr double CellSize=950.0;
	// Find the surface footprint above the viewer along the refracted rays.
	const FIntPoint Center(FMath::FloorToInt((Observer.X+Slope.X*Observer.Z)/CellSize),
		FMath::FloorToInt((Observer.Y+Slope.Y*Observer.Z)/CellSize));
	if (Center==LastRayCell && Slope.Equals(LastRaySlope,.002)) return;
	LastRayCell=Center;
	LastRaySlope=Slope;
	TArray<FTransform> Cards;
	Cards.SetNum(98);
	BeamVolumes.Reset(49);
	const FCollisionQueryParams Params(SCENE_QUERY_STAT(SunShaft),true);
	const FVector Travel(Slope.X,Slope.Y,-1.0);
	const FVector Axis=Travel.GetSafeNormal();
	const FVector Right=FVector::CrossProduct(Axis,FVector::ForwardVector).GetSafeNormal();
	const FVector Across=FVector::CrossProduct(Axis,Right);
	for (int32 X=-3;X<=3;++X)
		for (int32 Y=-3;Y<=3;++Y)
		{
			const FIntPoint Cell=Center+FIntPoint(X,Y);
			FRandomStream Rng(static_cast<int32>(GetTypeHash(Cell)^6029u));
			const double U=Rng.FRandRange(.15f,.85f);
			const double V=Rng.FRandRange(.15f,.85f);
			const FVector Surface((Cell.X+U)*CellSize,(Cell.Y+V)*CellSize,0);
			const FVector Top=Surface+Travel*65.0;
			const FVector End=Surface+Travel*4200.0;
			FBox Path(ForceInit);
			Path+=Top;
			Path+=End;
			float Fraction=1.0f;
			// A single centreline per shaft. Check only intersecting terrain
			// tiles and tagged rock bounds when the grid or sunlight changes.
			auto Clip=[&](const auto& Components)
			{
				for (const auto& Weak:Components)
				{
					UStaticMeshComponent* M=Weak.Get();
					if (!M || !M->Bounds.GetBox().Intersect(Path)) continue;
					FHitResult Hit;
					if (M->LineTraceComponent(Hit,Top,End,Params))
						Fraction=FMath::Min(Fraction,Hit.Time);
				}
			};
			Clip(Floors);
			Clip(RayRocks);
			const FVector Bottom=Top+(End-Top)*Fraction;
			float Ground=0;
			const bool Wet=(!FloorHeight(Top,Ground) || Ground<Top.Z) && Bottom.Z<-240;
			const double Length=FVector::Dist(Top,Bottom);
			const float Width=Rng.FRandRange(240,540);
			if (Wet && Length>1.) BeamVolumes.Add(FBeamVolume{Top,Axis,Length,Width*.46});
			// Stable slots keep per-instance animation phases fixed across cell crossings.
			const int32 Slot=2*((Cell.X%7+7)%7+7*((Cell.Y%7+7)%7));
			for (int32 Side=0;Side<2;++Side)
			{
				const FQuat Rot=FRotationMatrix::MakeFromXY(Side==0?Right:Across,Axis).ToQuat();
				Cards[Slot+Side]=FTransform(Rot,(Top+Bottom)*.5,
					Wet?FVector(Width*.01,Length*.01,1):FVector::ZeroVector);
			}
		}
	Rays->BatchUpdateInstancesTransforms(0,Cards,true,true,true);
}

void AShelfLife::BuildMarineSnow()
{
	UStaticMesh* Sphere=LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Sphere.Sphere"));
	UMaterialInterface* Material=PlanktonMaterial.Get();
	if (!Material) Material=LoadObject<UMaterialInterface>(nullptr,TEXT("/Game/Assets/ShelfLife/Lighting/M_MarineSnow.M_MarineSnow"));
	UE_LOG(LogTemp,Display,TEXT("BTS587: Drift material %s"),*GetNameSafe(Material));
	if (!Sphere) return;
	if (!Material) Material=Sphere->GetMaterial(0);
	if (!Material) return;
	UE_LOG(LogTemp,Display,TEXT("BTS588: Plankton %s"),*Material->GetName());
	MarineSnow=NewObject<UInstancedStaticMeshComponent>(this);
	AddInstanceComponent(MarineSnow);
	MarineSnow->SetupAttachment(SceneRoot);
	MarineSnow->SetMobility(EComponentMobility::Movable);
	MarineSnow->SetStaticMesh(Sphere);
	MarineSnow->SetMaterial(0,Material);
	MarineSnow->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	MarineSnow->SetGenerateOverlapEvents(false);
	MarineSnow->SetCastShadow(false);
	MarineSnow->SetCanEverAffectNavigation(false);
	MarineSnow->SetNumCustomDataFloats(1);
	MarineSnow->RegisterComponent();
	DriftTransforms.SetNum(DriftCount);
	for (int32 I=0;I<DriftCount;++I)
		MarineSnow->AddInstance(FTransform(FQuat::Identity,FVector::ZeroVector,FVector::ZeroVector),true);
	MarineSnow->SetVisibility(false);
}

void AShelfLife::UpdateMarineSnow(const FVector& Observer, bool bSubmerged)
{
	if (!MarineSnow) return;
	const float Gain=FMath::Clamp(CVarPlankton.GetValueOnGameThread(),0.f,3.f);
	const bool Visible=bSubmerged && Gain>0.f;
	MarineSnow->SetVisibility(Visible);
	if (!Visible) return;

	// Seven cells per axis. Wrap the ID, not the position, so an observer
	// crossing a boundary only recycles particles outside the visible sphere.
	constexpr double CellSize=400.;
	const FVector Drift(19.*DriftSeconds,9.*DriftSeconds,-4.*DriftSeconds);
	const FVector Grid=(Observer-Drift)/CellSize;
	const FIntVector Center(FMath::FloorToInt(Grid.X),FMath::FloorToInt(Grid.Y),FMath::FloorToInt(Grid.Z));
	auto Wrap=[](int32 V){ return (V%7+7)%7; };
	for (int32 X=-3;X<=3;++X)
		for (int32 Y=-3;Y<=3;++Y)
			for (int32 Z=-3;Z<=3;++Z)
			{
				const FIntVector Cell=Center+FIntVector(X,Y,Z);
				const int32 Slot=Wrap(Cell.X)+7*(Wrap(Cell.Y)+7*Wrap(Cell.Z));
				FRandomStream Rng(static_cast<int32>(GetTypeHash(Cell)));
				const double Phase=Rng.FRand()*TWO_PI;
				const FVector Eddy(26.*FMath::Sin(.76*DriftSeconds+Phase),
					20.*FMath::Cos(.55*DriftSeconds+Phase),13.*FMath::Sin(.82*DriftSeconds+Phase));
				const FVector P=(FVector(Cell.X,Cell.Y,Cell.Z)+FVector(Rng.FRand(),Rng.FRand(),Rng.FRand()))*CellSize+Drift+Eddy;
				const float Dist=static_cast<float>(FVector::Dist(P,Observer));
				const float Fade=FMath::SmoothStep(310.f,480.f,Dist)*(1.f-FMath::SmoothStep(870.f,1150.f,Dist))*
					FMath::SmoothStep(130.f,220.f,static_cast<float>(-P.Z));
				float CatchLight=0.f;
				if (Fade>0.f && BeamIllumination>0.f)
				{
					for (const FBeamVolume& Beam:BeamVolumes)
					{
						const FVector D=P-Beam.Top;
						const double Along=FVector::DotProduct(D,Beam.Axis);
						if (Along<=0. || Along>=Beam.Length) continue;
						const double R2=(D-Beam.Axis*Along).SizeSquared()/(Beam.Radius*Beam.Radius);
						if (R2>=1.) continue;
						const double Edge=FMath::SmoothStep(0.,80.,FMath::Min(Along,Beam.Length-Along));
						CatchLight=FMath::Max(CatchLight,static_cast<float>(Edge*(1.-R2)*(1.-R2)));
					}
				}
				const float Shine=CatchLight*BeamIllumination;
				const float Size=Rng.FRandRange(.012f,.029f)*Fade*Gain*(1.f+.42f*Shine);
				DriftTransforms[Slot]=FTransform(FQuat::Identity,P,FVector(Size));
				MarineSnow->SetCustomDataValue(Slot,0,Shine*Gain,false);
			}
	MarineSnow->BatchUpdateInstancesTransforms(0,DriftTransforms,true,true,true);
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
		if (Dt>0 && FVector::DistSquared2D(Group.Home,Observer)>FMath::Square(17000.0))
		{
			WriteIndex[Group.Species]+=Group.Fish.Num();
			continue;
		}
		Group.Angle=FMath::Fmod(Group.Angle+Dt*Group.Speed/FMath::Max(Group.Radius,100.0f),static_cast<float>(TWO_PI));
		const float Angle=Group.Angle;
		const FVector Tangent(-FMath::Sin(Angle),.75f*FMath::Cos(Angle),0);
		
		FVector Target=Group.Home+FVector(FMath::Cos(Angle)*Group.Radius,FMath::Sin(Angle)*Group.Radius*.75f,0);
		FVector Avoid=FVector::ZeroVector;
		if (bSubmerged)
		{
			const double SchoolKeepOut = (Group.Species < 6) ? 1050.0 : 1250.0;
			const FVector Delta=Group.Center-Observer;
			const double Dist=Delta.Size();
			if (Dist<SchoolKeepOut && Dist>1.0)
				Avoid+=Delta.GetSafeNormal2D()*((SchoolKeepOut-Dist)*0.95);
		}
		if (Group.Species<6)
		{
			for (const FVector& P : Predators)
			{
				const FVector Delta=Group.Center-P;
				const double Dist=Delta.Size();
				if (Dist<700 && Dist>1) Avoid+=Delta.GetSafeNormal2D()*((700-Dist)*.7);
			}
		}
		Group.Avoid=FMath::VInterpTo(Group.Avoid,Avoid.GetClampedToMaxSize(900),Dt,2.8f);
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
		// Hard hull exclusion bubble around Cockpit 07 v2 (1.4 m hull radius + fish length margin).
		const double HullClearanceCm = 285.0 + static_cast<double>(C.LengthMax) * 0.65;
		const double DeflectOuterCm = HullClearanceCm + 170.0;
		for (const FFish& Fish : Group.Fish)
		{
			const float Wiggle=FMath::Sin(SimTime*(Group.Species>=6?3.5f:6.2f)+Fish.Phase);
			FVector P=Group.Center+Swim.RotateVector(Fish.Offset+FVector(0,Wiggle*C.LengthMax*.075f,FMath::Sin(SimTime+Fish.Phase)*15));
			FRotator Rot=Swim;
			if (bSubmerged)
			{
				const FVector FromSub = P - Observer;
				const double SubDist = FromSub.Size();
				if (SubDist < DeflectOuterCm)
				{
					FVector EscapeDir = (SubDist > 1.0) ? (FromSub / SubDist) : FVector(FMath::Cos(Fish.Phase), FMath::Sin(Fish.Phase), 0.15);
					// Prefer parting sideways/upward around the viewport instead of diving into the seabed.
					EscapeDir.Z = FMath::Max(EscapeDir.Z, -0.25);
					EscapeDir.Normalize();
					if (SubDist < HullClearanceCm)
					{
						P = Observer + EscapeDir * HullClearanceCm;
					}
					else
					{
						const double AlphaPush = 1.0 - (SubDist - HullClearanceCm) / (DeflectOuterCm - HullClearanceCm);
						P += EscapeDir * (AlphaPush * AlphaPush * 110.0);
					}
					// Turn displaced fish smoothly along a tangent around the hull.
					const FVector SteerDir = (Tangent.GetSafeNormal() + EscapeDir * 1.15).GetSafeNormal();
					if (!SteerDir.IsNearlyZero())
					{
						Rot = SteerDir.Rotation();
					}
				}
			}
			float LocalGround=Ground;
			// Near-bottom species sample per individual; open-water schools
			// have generous altitude and share their center sample.
			if (Group.Species>=2 && Group.Species<=5) FloorHeight(P,LocalGround);
			if (LocalGround > -220) { P=Group.Center; LocalGround=static_cast<float>(Group.Center.Z)-Group.Altitude; }
			P.Z=FMath::Clamp(P.Z,FMath::Min(static_cast<double>(LocalGround+45.0f),-170.0),-170.0);
			// Re-verify hard horizontal clearance after Z clamping so floor clamp never pushes fish back inside cabin.
			if (bSubmerged)
			{
				const FVector FromSubAfter = P - Observer;
				if (FromSubAfter.SizeSquared() < HullClearanceCm * HullClearanceCm)
				{
					FVector FlatDir(FromSubAfter.X, FromSubAfter.Y, 0.0);
					if (!FlatDir.Normalize())
					{
						FlatDir = FVector(FMath::Cos(Fish.Phase), FMath::Sin(Fish.Phase), 0.0);
					}
					P.X = Observer.X + FlatDir.X * HullClearanceCm;
					P.Y = Observer.Y + FlatDir.Y * HullClearanceCm;
				}
			}
			Rot.Yaw+=MeshYawOffsets[Group.Species]+Wiggle*1.5f;
			Rot.Roll=Wiggle*1.0f;
			BatchTransforms[Group.Species][WriteIndex[Group.Species]++]=FTransform(Rot,P,FVector(Fish.Scale));
		}
	}
	}

void AShelfLife::RenderFish(float Alpha, const FVector& Observer, bool bAvoidSub)
{
	// Terrain and school AI run at 10 Hz. Interpolate positions and rotations
	// every rendered frame instead of presenting discrete simulation steps,
	// and enforce per-frame hull exclusion so fast submarine motion can never
	// clip fish through the cockpit glass between simulation steps.
	for (int32 S=0; S<SpeciesCount; ++S)
	{
		if (!Batches[S] || BatchTransforms[S].IsEmpty()) continue;
		auto& Display=DisplayTransforms[S];
		const double MinHullDist = 285.0 + static_cast<double>(Species[S].LengthMax) * 0.65;
		const double MinHullDistSq = MinHullDist * MinHullDist;
		for (int32 I=0;I<Display.Num();++I)
		{
			Display[I].Blend(PreviousTransforms[S][I],BatchTransforms[S][I],Alpha);
			if (bAvoidSub)
			{
				FVector Pos = Display[I].GetLocation();
				const FVector FromSub = Pos - Observer;
				const double DistSq = FromSub.SizeSquared();
				if (DistSq < MinHullDistSq)
				{
					FVector OutDir = (DistSq > 1.0) ? (FromSub / FMath::Sqrt(DistSq)) : FVector(1.0, 0.0, 0.1);
					OutDir.Z = FMath::Max(OutDir.Z, -0.2);
					OutDir.Normalize();
					Pos = Observer + OutDir * MinHullDist;
					Pos.Z = FMath::Min(Pos.Z, -170.0);
					Display[I].SetLocation(Pos);
				}
			}
		}
		Batches[S]->BatchUpdateInstancesTransforms(0,Display,true,true,false);
	}
}

void AShelfLife::UpdateLight(float Daylight, float Depth, bool bSubmerged)
{
	static IConsoleVariable* Preview=IConsoleManager::Get().FindConsoleVariable(TEXT("bts.DepthPreview"));
	const float OverrideM=Preview ? Preview->GetFloat() : -1.f;
	const float Fade=BTSDepth::Evaluate(OverrideM>=0.f ? OverrideM : Depth).Sun;
	const float Immersion=FMath::SmoothStep(0.3f,2.0f,Depth);
	static IConsoleVariable* SunDetail=IConsoleManager::Get().FindConsoleVariable(TEXT("bts.SunDetail"));
	const float Gain=SunDetail?FMath::Clamp(SunDetail->GetFloat(),0.0f,2.0f):1.0f;
	const float Strength=FMath::Clamp(RayStrength,0.0f,0.42f)*Daylight*Fade*Immersion*Gain;
	BeamIllumination=(RayMID && bSubmerged && Strength>.002f) ? FMath::Clamp(Strength/.34f,0.f,1.4f) : 0.f;
	if (RayMID)
	{
		RayMID->SetScalarParameterValue(TEXT("RayStrength"),Strength);
		Rays->SetVisibility(bSubmerged && Strength>.002f);
	}
	if (FishDaylight)
		FishDaylight->SetIntensity(bSubmerged ? 8.0f*Daylight*Fade*Immersion : 0.0f);
	const float Bounce=FMath::Clamp(CVarFishFill.GetValueOnGameThread(),0.0f,1.0f);
	const float ColorFill=bSubmerged ? Bounce*Daylight*Fade*Immersion : 0.0f;
	for (const auto& MID:FishMIDs)
		if (MID) MID->SetScalarParameterValue(TEXT("FishColorFill"),ColorFill);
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
	const FVector Observer=Pawn?Pawn->GetActorLocation():FVector::ZeroVector;
	if (!bSubmerged)
	{
		UpdateMarineSnow(Observer,false);
		return;
	}
	if (RayMID && Rays && Rays->IsVisible())
	{
		const float Elev=FMath::DegreesToRadians(Ship?Ship->GetSunElevationDeg():64.0f);
		const float Yaw=FMath::DegreesToRadians(Ship?Ship->GetSunYawDeg():-35.0f);
		const float SinWater=FMath::Cos(Elev)/1.333f;
		const float Slope=SinWater/FMath::Sqrt(1.0f-SinWater*SinWater);
		const float Chop=Ship?FMath::SmoothStep(.25f,5.0f,Ship->GetEstimatedWaveHeightMeters()):.15f;
		RayMID->SetScalarParameterValue(TEXT("RayChop"),Chop);
		UpdateRayField(Observer,FVector2D(Slope*FMath::Cos(Yaw),Slope*FMath::Sin(Yaw)));
	}
	constexpr float Step=.10f;
	Accumulator+=FMath::Min(DeltaSeconds,.25f);
	if (Accumulator>=Step)
	{
		// Use the currently displayed transforms as the next interpolation
		// start, avoiding discontinuities even on a slow/stuttering frame.
		PreviousTransforms=DisplayTransforms;
		const float Dt=Accumulator;
		Accumulator=0;
		Simulate(Dt,Observer,true);
	}
	DriftSeconds+=DeltaSeconds;
	UpdateMarineSnow(Observer,true);
	RenderFish(FMath::Clamp(Accumulator/Step,0.0f,1.0f), Observer, true);
}
