#include "Ocean/CoralColonies.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
#include "Components/HierarchicalInstancedStaticMeshComponent.h"
#include "Components/SceneComponent.h"
#include "Engine/StaticMesh.h"
#include "Engine/TargetPoint.h"
#include "EngineUtils.h"
#include "Engine/World.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "GameFramework/PlayerController.h"
#include "HAL/IConsoleManager.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Math/RotationMatrix.h"

namespace
{
	TAutoConsoleVariable<float> CVarCoralSway(TEXT("bts.CoralSway"),1.f,
		TEXT("Soft reef movement: 0 off, 1 normal, 3 exaggerated test."));
	// Angle about the embedded base, in degrees. Rigid species remain hierarchical.
	constexpr float RockAngle[]={0.f,1.55f,2.25f,6.f,0.f,7.f,0.f,0.f,1.65f,1.95f,0.f,0.f,0.f};
	const float SpeciesSizeCm[] = {205,125,142,174,132,185,140,118,133,136,75,31,70};
	constexpr int32 SpeciesCount = UE_ARRAY_COUNT(SpeciesSizeCm);
	static_assert(UE_ARRAY_COUNT(RockAngle)==SpeciesCount);
	constexpr int32 TexturedCount = 10;

	bool SurfaceHit(UStaticMeshComponent* Mesh,const FVector& A,const FVector& B,FHitResult& Hit)
	{
		const FCollisionQueryParams Params(SCENE_QUERY_STAT(CoralSurface),true);
		if (!Mesh || !Mesh->LineTraceComponent(Hit,A,B,Params)) return false;
		if (FVector::DotProduct(Hit.ImpactNormal,A-Hit.ImpactPoint)<0) Hit.ImpactNormal *= -1;
		return Hit.ImpactNormal.Z > -.12 && Hit.ImpactPoint.Z < -170 && Hit.ImpactPoint.Z > -5800;
	}

	FIntVector Cell(const FVector& P)
	{
		return FIntVector(FMath::FloorToInt(P.X/220),FMath::FloorToInt(P.Y/220),FMath::FloorToInt(P.Z/220));
	}
	struct FColonyPoint { FVector Pos; float Radius; };
}

ACoralColonies::ACoralColonies()
{
	PrimaryActorTick.bCanEverTick = true;
	PrimaryActorTick.TickInterval = 0.f;
	SceneRoot = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	SetRootComponent(SceneRoot);
}

void ACoralColonies::BeginPlay()
{
	Super::BeginPlay();
	BeneathGeology::FSolids Rocks;
	BeneathGeology::Gather(GetWorld(),Rocks);
	BeneathSeabed::FTiles Floors;
	BeneathSeabed::Gather(GetWorld(),Floors);
	if (Rocks.IsEmpty() || Floors.IsEmpty())
	{
		UE_LOG(LogTemp,Warning,TEXT("Coral: install geology and archipelago first."));
		return;
	}
	TArray<TArray<FTransform>> Transforms;
	Transforms.SetNum(SpeciesCount);
	Batches.SetNum(SpeciesCount);
	TArray<FBox> Bounds;
	Bounds.SetNum(SpeciesCount);
	for (int32 S=0;S<SpeciesCount;++S)
	{
		if (!CoralMeshes.IsValidIndex(S) || !CoralMeshes[S]) continue;
		Bounds[S]=CoralMeshes[S]->GetBoundingBox();
	}
	FRandomStream Rng(391172);
	TMap<FIntVector,TArray<FColonyPoint>> Occupied;
	int32 Total=0, RockTotal=0;
	const int32 Budget=FMath::Clamp(MaxInstances,100,18000);
	const int32 RockBudget=FMath::RoundToInt(Budget*.91f);
	auto Add = [&](int32 Species,const FVector& P,const FVector& SurfaceNormal,bool bRock)->bool
	{
		if (Total>=Budget || !CoralMeshes.IsValidIndex(Species) || !CoralMeshes[Species]) return false;
		if (P.Z > -170 || P.Z < -5800 || FVector2D(P.X,P.Y).SizeSquared()<3500.0*3500.0) return false;
		const FVector Size=Bounds[Species].GetSize();
		const double MaxSize=FMath::Max3(Size.X,Size.Y,Size.Z);
		if (MaxSize < .01) return false;
		const float Length=SpeciesSizeCm[Species]*Rng.FRandRange(.8f,1.2f)*(bRock?FMath::Sqrt(FMath::Clamp(ColonyDensity,0.25f,2.0f)):1.0f);
		const double Scale=Length/MaxSize;
		const float Radius=FMath::Clamp(static_cast<float>(FMath::Max(Size.X,Size.Y)*Scale*.37),24.0f,90.0f);
		const FIntVector Key=Cell(P);
		for (int32 X=-1;X<=1;++X)
			for (int32 Y=-1;Y<=1;++Y)
				for (int32 Z=-1;Z<=1;++Z)
					if (const auto* Near=Occupied.Find(Key+FIntVector(X,Y,Z)))
						for (const FColonyPoint& Other:*Near)
							if (FVector::DistSquared(P,Other.Pos)<FMath::Square(Radius+Other.Radius)*(bRock?.56f:.76f)) return false;

		// Align local growth axis to the actual collision normal; preserve
		// the original authored material, UVs and proportions.
		const FVector Normal=SurfaceNormal.GetSafeNormal();
		if (Normal.IsNearlyZero()) return false;
		const FQuat Rotation=FRotationMatrix::MakeFromZ(Normal).ToQuat()
			* FQuat(FVector::UpVector,Rng.FRandRange(0.0f,static_cast<float>(TWO_PI)));
		const FVector Bottom(Bounds[Species].GetCenter().X,Bounds[Species].GetCenter().Y,Bounds[Species].Min.Z);
		const FVector Origin=P-Rotation.RotateVector(Bottom*Scale)-Normal*FMath::Min(8.0f,Length*.07f);
		Transforms[Species].Add(FTransform(Rotation,Origin,FVector(Scale)));
		Occupied.FindOrAdd(Key).Add({P,Radius});
		++Total;
		if (bRock) ++RockTotal;
		return true;
	};

	// Stable order: prioritize the visually important reefs close to Savvy.
	Rocks.RemoveAll([](const auto& W){return !W.IsValid();});
	Rocks.Sort([](const auto& A,const auto& B)
	{
		const FVector PA=A.Get()->Bounds.Origin,PB=B.Get()->Bounds.Origin;
		const double DA=PA.SizeSquared2D(),DB=PB.SizeSquared2D();
		if (DA!=DB) return DA<DB;
		return A.Get()->GetOwner()->GetName()<B.Get()->GetOwner()->GetName();
	});
	int32 PatchCount=0;
	// Give every eligible formation a share, weighted toward the starter reefs.
	// Sample top and all four sides rather than isolated 2m-radius patches.
	struct FReefSurface { UStaticMeshComponent* Rock; FBox Box; double Weight; };
	TArray<FReefSurface> Surfaces;
	double RemainingWeight=0;
	for (const auto& Weak:Rocks)
	{
		UStaticMeshComponent* Rock=Weak.Get();
		if (!Rock) continue;
		const FBox Box=Rock->Bounds.GetBox();
		if (Box.Max.Z<-5800 || Box.Min.Z>-170) continue;
		const FVector S=Box.GetSize();
		const double Area=S.X*S.Y+2*(S.X+S.Y)*S.Z;
		const double Distance=Box.GetCenter().Size2D();
		const double Weight=FMath::Max(1.0,Area/16000.0)*FMath::Lerp(4.0,0.45,FMath::Clamp(Distance/30000.0,0.0,1.0));
		Surfaces.Add({Rock,Box,Weight});
		RemainingWeight+=Weight;
	}
	for (const FReefSurface& Reef:Surfaces)
	{
		if (RockTotal>=RockBudget) break;
		UStaticMeshComponent* Rock=Reef.Rock;
		const FBox Box=Reef.Box;
		const FVector S=Box.GetSize();
		const int32 Target=FMath::Clamp(FMath::RoundToInt(static_cast<float>((RockBudget-RockTotal)*Reef.Weight/FMath::Max(1.0,RemainingWeight))),1,700);
		RemainingWeight-=Reef.Weight;
		const bool bCaveInterior=Rock->GetStaticMesh() && Rock->GetStaticMesh()->GetPathName().Contains(TEXT("caveinterior"),ESearchCase::IgnoreCase);
		int32 Made=0;
		const double TopArea=S.X*S.Y, XArea=S.Y*S.Z, YArea=S.X*S.Z;
		const double Area=TopArea+2*XArea+2*YArea;
		for (int32 Try=0;Try<Target*10 && Made<Target && RockTotal<RockBudget;++Try)
		{
			const double Pick=Rng.FRand()*Area;
			const int32 Face=bCaveInterior || Pick<TopArea ? 0 : Pick<TopArea+XArea ? 1 :
				Pick<TopArea+2*XArea ? 2 : Pick<TopArea+2*XArea+YArea ? 3 : 4;
			const double X=Rng.FRandRange(Box.Min.X,Box.Max.X);
			const double Y=Rng.FRandRange(Box.Min.Y,Box.Max.Y);
			const double Z=Rng.FRandRange(Box.Min.Z,Box.Max.Z);
			FVector A(X,Y,Box.Max.Z+100), B(X,Y,Box.Min.Z-100);
			if (Face==1) { A=FVector(Box.Min.X-100,Y,Z); B=FVector(Box.Max.X+100,Y,Z); }
			if (Face==2) { A=FVector(Box.Max.X+100,Y,Z); B=FVector(Box.Min.X-100,Y,Z); }
			if (Face==3) { A=FVector(X,Box.Min.Y-100,Z); B=FVector(X,Box.Max.Y+100,Z); }
			if (Face==4) { A=FVector(X,Box.Max.Y+100,Z); B=FVector(X,Box.Min.Y-100,Z); }
			FHitResult Hit;
			if (!SurfaceHit(Rock,A,B,Hit)) continue;
			float Ground=0;
			if (BeneathSeabed::Sample(Floors,Hit.ImpactPoint,Ground) && Hit.ImpactPoint.Z<Ground-10) continue;
			// Stable local species neighbourhoods with occasional mixed coral.
			const FIntVector Cluster(FMath::FloorToInt(Hit.ImpactPoint.X/450),FMath::FloorToInt(Hit.ImpactPoint.Y/450),FMath::FloorToInt(Hit.ImpactPoint.Z/350));
			const int32 Dominant=static_cast<int32>(GetTypeHash(Cluster)%TexturedCount);
			const int32 Species=Rng.FRand()<.58f ? Dominant:Rng.RandRange(0,TexturedCount-1);
			if (Add(Species,Hit.ImpactPoint,Hit.ImpactNormal,true)) ++Made;
		}
		if (Made>0) ++PatchCount;
	}
	// Small banks around the existing shallow habitat markers. Keep open
	// sand between tightly grouped patches. Avoid the ship's anchorage.
	TArray<FVector> Habitats;
	for (TActorIterator<ATargetPoint> It(GetWorld());It;++It)
		if (It->ActorHasTag(TEXT("BeneathReefHabitat"))) Habitats.Add(It->GetActorLocation());
	Habitats.Sort([](const FVector& A,const FVector& B){return A.SizeSquared2D()<B.SizeSquared2D();});
	// Recover the survey basis from the actual imported terrain mesh bounds.
	FVector C11=FVector::ZeroVector,C21=FVector::ZeroVector,C12=FVector::ZeroVector;
	bool H11=false,H21=false,H12=false;
	for (const auto& Weak:Floors)
	{
		const UStaticMeshComponent* Floor=Weak.Get();
		if (!Floor || !Floor->GetStaticMesh()) continue;
		const FString Name=Floor->GetStaticMesh()->GetName();
		if (Name.Contains(TEXT("Archipelago_1_1"))) {C11=Floor->Bounds.Origin;H11=true;}
		else if (Name.Contains(TEXT("Archipelago_2_1"))) {C21=Floor->Bounds.Origin;H21=true;}
		else if (Name.Contains(TEXT("Archipelago_1_2"))) {C12=Floor->Bounds.Origin;H12=true;}
	}
	FVector East=C21-C11,North=C12-C11;
	East.Z=North.Z=0;
	East.Normalize();North.Normalize();
	const bool bSurvey=H11 && H21 && H12 && !East.IsNearlyZero() && !North.IsNearlyZero();
	auto ProtectedBank=[&](const FVector& P)
	{
		if (!bSurvey) return false;
		// Survey origin is the anchorage (505,500); preserve the ship lane,
		// Labyrinth channel, and Blue Hole mouth as in the geology plan.
		const double X=505.0+FVector::DotProduct(P,East)*.01;
		const double Y=500.0+FVector::DotProduct(P,North)*.01;
		return (X>457 && X<568 && FMath::Abs(Y-500)<20)
			|| FMath::Square(X-710)+FMath::Square(Y-250)<FMath::Square(47.0)
			|| (Y>195 && Y<365 && FMath::Abs(X-(500+28*FMath::Sin((Y-230)/55)))<14);
	};
	for (const FVector& Home:Habitats)
	{
		const int32 PatchLimit=FMath::Clamp(FMath::RoundToInt(6*ColonyDensity),2,12);
		for (int32 Patch=0;Patch<PatchLimit && Total<Budget;++Patch)
		{
			const float Theta=Rng.FRandRange(0,static_cast<float>(TWO_PI));
			const float D=Rng.FRandRange(300,1000);
			const FVector Center=Home+FVector(FMath::Cos(Theta)*D,FMath::Sin(Theta)*D,0);
			const int32 Dominant=Rng.RandRange(0,TexturedCount-1);
			int32 Made=0;
			const int32 Target=FMath::Clamp(FMath::RoundToInt(14*ColonyDensity),5,28);
			for (int32 Try=0;Try<Target*4 && Made<Target && Total<Budget;++Try)
			{
				const float A=Rng.FRandRange(0,static_cast<float>(TWO_PI));
				const float R=Rng.FRandRange(25,235);
				FVector P=Center+FVector(FMath::Cos(A)*R,FMath::Sin(A)*R,0);
				if (ProtectedBank(P)) continue;
				float Z=0;
				if (!BeneathSeabed::Sample(Floors,P,Z) || Z>-400 || Z<-3500) continue;
				P.Z=Z;
				if (BeneathGeology::OverlapsBounds(Rocks,P,FVector(65,65,90))) continue;
				const int32 Species=Rng.FRand()<.09f ? Rng.RandRange(TexturedCount,SpeciesCount-1) :
					(Rng.FRand()<.58f ? Dominant:Rng.RandRange(0,TexturedCount-1));
				if (Add(Species,P,FVector::UpVector,false)) ++Made;
			}
			if (Made>0) ++PatchCount;
		}
	}
	for (int32 S=0;S<SpeciesCount;++S)
	{
		if (Transforms[S].IsEmpty() || !CoralMeshes.IsValidIndex(S) || !CoralMeshes[S]) continue;
		// Avoid rebuilding a hierarchical tree for every moving colony.
		const bool Soft=RockAngle[S]>0.f;
		UInstancedStaticMeshComponent* Batch=Soft ? NewObject<UInstancedStaticMeshComponent>(this)
			: NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
		AddInstanceComponent(Batch);
		Batch->SetupAttachment(SceneRoot);
		Batch->SetMobility(EComponentMobility::Movable);
		Batch->SetStaticMesh(CoralMeshes[S].Get());
		Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Batch->SetGenerateOverlapEvents(false);
		Batch->SetCanEverAffectNavigation(false);
		Batch->SetCastShadow(false);
		Batch->SetLightingChannels(true,false,true);
		Batch->SetCullDistances(FMath::RoundToInt(CullDistanceCm*.65f),CullDistanceCm);
		Batch->RegisterComponent();
		if (SwayMaterials.IsValidIndex(S) && SwayMaterials[S])
		{
			if (UMaterialInstanceDynamic* Sway=Batch->CreateDynamicMaterialInstance(0,SwayMaterials[S].Get()))
			{
				SwayMIDs.Add(Sway);
				Batch->SetBoundsScale(1.25f);
			}
		}
		Batch->AddInstances(Transforms[S],false,true,false);
		Batches[S]=Batch;
		if (Soft)
		{
			FFlexibleBatch& Group=Flexible.AddDefaulted_GetRef();
			Group.Species=S;
			Group.LocalBase=Bounds[S].GetCenter();
			Group.LocalBase.Z=Bounds[S].Min.Z;
			Group.Rest=MoveTemp(Transforms[S]);
			Group.Moving.SetNumZeroed(Group.Rest.Num());
		}
	}
	SetActorTickEnabled(!Flexible.IsEmpty() || !SwayMIDs.IsEmpty());
	UE_LOG(LogTemp,Display,TEXT("BTS588: %d flexible coral batches, %d optional GPU materials"),Flexible.Num(),SwayMIDs.Num());
	UE_LOG(LogTemp,Display,TEXT("BTS587: %d swaying species batches"),SwayMIDs.Num());
	UE_LOG(LogTemp,Display,TEXT("Coral: %d colonies/details (%d on rock faces), %d populated patches, budget %d."),Total,RockTotal,PatchCount,Budget);
}

void ACoralColonies::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	const float Gain=FMath::Clamp(CVarCoralSway.GetValueOnGameThread(),0.f,3.f);
	if (Gain==0.f && LastSway==0.f) return;
	APlayerController* PC=GetWorld()->GetFirstPlayerController();
	if (!PC) return;
	if (Gain!=LastSway)
	{
		for (const auto& MID:SwayMIDs)
			if (MID) MID->SetScalarParameterValue(TEXT("SwayGain"),FMath::Min(Gain,1.5f));
		LastSway=Gain;
	}
	MotionTime+=DeltaSeconds;
	FVector Eye;
	FRotator ViewRotation;
	PC->GetPlayerViewPoint(Eye,ViewRotation);
	int32 Active=0;
	for (FFlexibleBatch& Group:Flexible)
	{
		UInstancedStaticMeshComponent* Batch=Batches[Group.Species].Get();
		int32 Pending=INDEX_NONE;
		FTransform PendingPose;
		for (int32 I=0;I<Group.Rest.Num();++I)
		{
			const FTransform& Rest=Group.Rest[I];
			const double DistanceSq=FVector::DistSquared(Eye,Rest.GetLocation());
			const bool Near=Gain>0.f && DistanceSq<3600.*3600.;
			if (!Near && !Group.Moving[I]) continue;
			Group.Moving[I]=Near;
			FTransform Pose=Rest;
			if (Near)
			{
				++Active;
				const FVector Pivot=Rest.TransformPosition(Group.LocalBase);
				const double Fade=1.-FMath::SmoothStep(1800.,3600.,FMath::Sqrt(DistanceSq));
				const double Phase=Pivot.X*.0018+Pivot.Y*.0011+Pivot.Z*.0007;
				const double Surge=.74*FMath::Sin(1.39*MotionTime-Phase)
					+.26*FMath::Sin(2.17*MotionTime+I*1.37);
				const double Angle=FMath::DegreesToRadians(RockAngle[Group.Species]*Gain*Fade*Surge);
				const FQuat Tilt(Rest.GetRotation().GetAxisX(),Angle);
				Pose.SetRotation(Tilt*Rest.GetRotation());
				Pose.SetTranslation(Pivot+Tilt.RotateVector(Rest.GetLocation()-Pivot));
			}
			if (Pending!=INDEX_NONE) Batch->UpdateInstanceTransform(Pending,PendingPose,true,false,false);
			Pending=I;
			PendingPose=Pose;
		}
		if (Pending!=INDEX_NONE) Batch->UpdateInstanceTransform(Pending,PendingPose,true,true,false);
	}
	if (Gain>2.f && static_cast<int32>(MotionTime*.5)!=static_cast<int32>((MotionTime-DeltaSeconds)*.5))
		UE_LOG(LogTemp,Display,TEXT("BTS588: %d moving colonies within 36m"),Active);
}
