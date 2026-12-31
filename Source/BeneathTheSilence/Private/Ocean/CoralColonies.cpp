#include "Ocean/CoralColonies.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
#include "Components/HierarchicalInstancedStaticMeshComponent.h"
#include "Components/SceneComponent.h"
#include "Engine/StaticMesh.h"
#include "Engine/TargetPoint.h"
#include "EngineUtils.h"
#include "Math/RotationMatrix.h"

namespace
{
	const float SpeciesSizeCm[] = {135,80,91,112,85,120,90,76,86,88,75,31,70};
	constexpr int32 SpeciesCount = UE_ARRAY_COUNT(SpeciesSizeCm);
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
		return FIntVector(FMath::FloorToInt(P.X/125),FMath::FloorToInt(P.Y/125),FMath::FloorToInt(P.Z/125));
	}
	struct FColonyPoint { FVector Pos; float Radius; };
}

ACoralColonies::ACoralColonies()
{
	PrimaryActorTick.bCanEverTick = false;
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
	const int32 Budget=FMath::Clamp(MaxInstances,100,9000);
	const int32 RockBudget=FMath::RoundToInt(Budget*.79f);
	auto Add = [&](int32 Species,const FVector& P,const FVector& SurfaceNormal,bool bRock)->bool
	{
		if (Total>=Budget || !CoralMeshes.IsValidIndex(Species) || !CoralMeshes[Species]) return false;
		if (P.Z > -170 || P.Z < -5800 || FVector2D(P.X,P.Y).SizeSquared()<3500.0*3500.0) return false;
		const FVector Size=Bounds[Species].GetSize();
		const double MaxSize=FMath::Max3(Size.X,Size.Y,Size.Z);
		if (MaxSize < .01) return false;
		const float Length=SpeciesSizeCm[Species]*Rng.FRandRange(.8f,1.2f);
		const double Scale=Length/MaxSize;
		const float Radius=FMath::Clamp(static_cast<float>(FMath::Max(Size.X,Size.Y)*Scale*.37),20.0f,60.0f);
		const FIntVector Key=Cell(P);
		for (int32 X=-1;X<=1;++X)
			for (int32 Y=-1;Y<=1;++Y)
				for (int32 Z=-1;Z<=1;++Z)
					if (const auto* Near=Occupied.Find(Key+FIntVector(X,Y,Z)))
						for (const FColonyPoint& Other:*Near)
							if (FVector::DistSquared(P,Other.Pos)<FMath::Square(Radius+Other.Radius)*.76f) return false;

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
	for (const auto& Weak:Rocks)
	{
		if (RockTotal>=RockBudget) break;
		UStaticMeshComponent* Rock=Weak.Get();
		if (!Rock) continue;
		const FBox Box=Rock->Bounds.GetBox();
		if (Box.Max.Z<-5800 || Box.Min.Z>-170) continue;
		const FVector S=Box.GetSize();
		const bool bCaveInterior=Rock->GetStaticMesh() && Rock->GetStaticMesh()->GetPathName().Contains(TEXT("caveinterior"),ESearchCase::IgnoreCase);
		// Cave portals are preferentially dressed from above. No corals
		// are deliberately spawned into an opening or through an arch.
		const int32 Patches=FMath::Clamp(FMath::RoundToInt((S.X+S.Y)/650.0*ColonyDensity),2,7);
		for (int32 Patch=0;Patch<Patches && RockTotal<RockBudget;++Patch)
		{
			FHitResult Anchor;
			bool bHit=false;
			for (int32 Try=0;Try<8 && !bHit;++Try)
			{
				const int32 Face=(Try<4 || bCaveInterior)?0:Rng.RandRange(0,4);
				const float X=Rng.FRandRange(Box.Min.X+S.X*.08,Box.Max.X-S.X*.08);
				const float Y=Rng.FRandRange(Box.Min.Y+S.Y*.08,Box.Max.Y-S.Y*.08);
				const float Z=Rng.FRandRange(Box.Min.Z+S.Z*.18,Box.Max.Z-S.Z*.12);
				FVector A(X,Y,Box.Max.Z+150), B(X,Y,Box.Min.Z-150);
				if (Face==1) { A=FVector(Box.Min.X-150,Y,Z);B=FVector(Box.Max.X+150,Y,Z); }
				if (Face==2) { A=FVector(Box.Max.X+150,Y,Z);B=FVector(Box.Min.X-150,Y,Z); }
				if (Face==3) { A=FVector(X,Box.Min.Y-150,Z);B=FVector(X,Box.Max.Y+150,Z); }
				if (Face==4) { A=FVector(X,Box.Max.Y+150,Z);B=FVector(X,Box.Min.Y-150,Z); }
				bHit=SurfaceHit(Rock,A,B,Anchor);
			}
			if (!bHit) continue;
			const FVector N=Anchor.ImpactNormal.GetSafeNormal();
			const auto Frame=FRotationMatrix::MakeFromZ(N);
			const FVector U=Frame.GetScaledAxis(EAxis::X), V=Frame.GetScaledAxis(EAxis::Y);
			const int32 Dominant=Rng.RandRange(0,TexturedCount-1);
			const int32 Target=FMath::Clamp(FMath::RoundToInt(12*ColonyDensity),5,24);
			const float Spread=Rng.FRandRange(155,280)*FMath::Sqrt(ColonyDensity);
			int32 Made=0;
			for (int32 Try=0;Try<Target*4 && Made<Target && RockTotal<RockBudget;++Try)
			{
				const float A=Rng.FRandRange(0,static_cast<float>(TWO_PI));
				const float R=Spread*FMath::Sqrt(Rng.FRand());
				const FVector P=Anchor.ImpactPoint+(U*FMath::Cos(A)+V*FMath::Sin(A))*R;
				FHitResult Hit;
				if (!SurfaceHit(Rock,P+N*240,P-N*270,Hit) || FVector::DotProduct(N,Hit.ImpactNormal)<.55)
					continue;
				const int32 Species=Rng.FRand()<.57f ? Dominant:Rng.RandRange(0,TexturedCount-1);
				if (Add(Species,Hit.ImpactPoint,Hit.ImpactNormal,true)) ++Made;
			}
			if (Made>0) ++PatchCount;
		}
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
		UHierarchicalInstancedStaticMeshComponent* Batch=NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
		AddInstanceComponent(Batch);
		Batch->SetupAttachment(SceneRoot);
		Batch->SetMobility(EComponentMobility::Movable);
		Batch->SetStaticMesh(CoralMeshes[S].Get());
		Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Batch->SetGenerateOverlapEvents(false);
		Batch->SetCanEverAffectNavigation(false);
		Batch->SetCastShadow(false);
		Batch->SetLightingChannels(true,false,true);
		Batch->SetCullDistances(FMath::RoundToInt(CullDistanceCm*.75f),CullDistanceCm);
		Batch->RegisterComponent();
		Batch->AddInstances(Transforms[S],false,true,false);
		Batches[S]=Batch;
	}
	UE_LOG(LogTemp,Display,TEXT("Coral: %d colonies/details (%d on rock faces), %d populated patches, budget %d."),Total,RockTotal,PatchCount,Budget);
}
