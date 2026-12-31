#include "Ocean/MegalodonRoamer.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
#include "Components/SceneComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/PoseableMeshComponent.h"
#include "Engine/SkeletalMesh.h"
#include "Animation/AnimSequence.h"
#include "Animation/Skeleton.h"
#include "GameFramework/PlayerController.h"
#include "Submarine/SubmarinePawn.h"

AMegalodonRoamer::AMegalodonRoamer()
{
	PrimaryActorTick.bCanEverTick = true;
	Root = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	SetRootComponent(Root);
	Animated = CreateDefaultSubobject<USkeletalMeshComponent>(TEXT("AnimatedShark"));
	Procedural = CreateDefaultSubobject<UPoseableMeshComponent>(TEXT("ProceduralShark"));
	for (USkinnedMeshComponent* Comp : {static_cast<USkinnedMeshComponent*>(Animated.Get()), static_cast<USkinnedMeshComponent*>(Procedural.Get())})
	{
		Comp->SetupAttachment(Root);
		Comp->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Comp->SetGenerateOverlapEvents(false);
		Comp->SetCastShadow(false);
		Comp->SetLightingChannels(true,false,true); // same existing shelf fish daylight
		Comp->SetVisibility(false);
	}
}

bool AMegalodonRoamer::FindRoute(float HalfHeightCm)
{
	BeneathSeabed::FTiles Floors;
	BeneathSeabed::Gather(GetWorld(), Floors);
	BeneathGeology::FSolids Rocks;
	BeneathGeology::Gather(GetWorld(), Rocks);
	if (Floors.IsEmpty()) return false;
	const FVector Origin = GetActorLocation();
	const float WaterMargin = FMath::Max(550.0f, HalfHeightCm + 220.0f);
	const float Depth = WaterMargin + 100.0f;
	const float NeedFloor = -(Depth + HalfHeightCm + 220.0f);
	const float Footprint = LengthMeters * 50.0f;
	// Search rings of nearby centers. Validate the entire circular corridor
	// including the nose/tail footprint before enabling the actor.
	const float CenterDistances[] = {4300, 6500, 8500, 12000, 17000, 23000};
	const float Radii[] = {2600, 3300, 2200};
	for (float Distance : CenterDistances)
	{
		for (int32 Dir = 0; Dir < 16; ++Dir)
		{
			const float A = Dir * TWO_PI / 16.0f;
			const FVector Center = FVector(Origin.X,Origin.Y,-Depth) + FVector(FMath::Cos(A)*Distance,FMath::Sin(A)*Distance,0);
			for (float R : Radii)
			{
				bool bSafe = true;
				for (int32 I = 0; I < 48 && bSafe; ++I)
				{
					const float T = I * TWO_PI / 48.0f;
					const FVector Radial(FMath::Cos(T),FMath::Sin(T),0);
					const FVector Tangent(-Radial.Y,Radial.X,0);
					const FVector P = Center + Radial * R;
					for (const FVector& Test : {P, P + Tangent * Footprint, P - Tangent * Footprint, P + Radial * (Footprint*.45f), P - Radial * (Footprint*.45f)})
					{
						float Floor = 0.0f;
						if (!BeneathSeabed::Sample(Floors,Test,Floor) || Floor > NeedFloor ||
							BeneathGeology::OverlapsBounds(Rocks, Test, FVector(300,300,HalfHeightCm+180)))
						{
							bSafe = false;
							break;
						}
					}
				}
				if (!bSafe) continue;
				RadiusCm = R;
				RouteCenter = Center;
				// Begin on the near side, then cruise tangentially, not at the player.
				Angle = FMath::Atan2(Origin.Y-Center.Y,Origin.X-Center.X);
				return true;
			}
		}
	}
	return false;
}

void AMegalodonRoamer::ConfigureRig()
{
	const FReferenceSkeleton& Ref = SharkMesh->GetRefSkeleton();
	Rest = Ref.GetRefBonePose();
	TArray<FTransform> Global;
	Global.SetNum(Rest.Num());
	for (int32 I = 0; I < Rest.Num(); ++I)
	{
		const int32 Parent = Ref.GetParentIndex(I);
		Global[I] = Parent == INDEX_NONE ? Rest[I] : Rest[I] * Global[Parent];
	}
	const FBoxSphereBounds Bounds = SharkMesh->GetImportedBounds();
	const FVector Ext = Bounds.BoxExtent;
	const double Long = FMath::Max(Ext.X,Ext.Y);
	FVector Forward = Ext.X >= Ext.Y ? FVector::ForwardVector : FVector::RightVector;
	FVector Head = FVector::ZeroVector, Tail = FVector::ZeroVector;
	int32 HeadCount = 0, TailCount = 0;
	for (int32 I = 1; I < Rest.Num(); ++I)
	{
		const FString N = Ref.GetBoneName(I).ToString().ToLower();
		if (N.Contains(TEXT("head")) || N.Contains(TEXT("snout"))) { Head += Global[I].GetLocation(); ++HeadCount; }
		if (N.Contains(TEXT("tail")) || N.Contains(TEXT("caudal"))) { Tail += Global[I].GetLocation(); ++TailCount; }
	}
	FVector Hint = FVector::ZeroVector;
	if (HeadCount && TailCount) Hint = Head / HeadCount - Tail / TailCount;
	else if (HeadCount) Hint = Head / HeadCount - Bounds.Origin;
	else if (TailCount) Hint = Bounds.Origin - Tail / TailCount;
	Hint.Z = 0;
	if (FMath::Abs(FVector::DotProduct(Hint,Forward)) > Long * .12)
	{
		if (FVector::DotProduct(Hint,Forward) < 0) Forward *= -1;
	}
	else UE_LOG(LogTemp, Warning, TEXT("Megalodon: nose direction uncertain; adjust Mesh Yaw Correction by 180 if backwards."));
	MeshYaw = -FMath::RadiansToDegrees(FMath::Atan2(Forward.Y,Forward.X));
	Scale = LengthMeters * 100.0f / FMath::Max(1.0, Long*2.0);
	ParentUpAxes.SetNum(Rest.Num());
	TailBones.Reset();
	for (int32 I = 1; I < Rest.Num(); ++I)
	{
		const int32 Parent = Ref.GetParentIndex(I);
		if (Parent == INDEX_NONE) continue;
		ParentUpAxes[I] = Global[Parent].GetRotation().UnrotateVector(FVector::UpVector);
		const FString N = Ref.GetBoneName(I).ToString().ToLower();
		const bool bNamed = N.Contains(TEXT("tail")) || N.Contains(TEXT("caudal")) || N.Contains(TEXT("spine"));
		const bool bFin = N.Contains(TEXT("fin")) || N.Contains(TEXT("jaw")) || N.Contains(TEXT("head")) || N.Contains(TEXT("eye"));
		const FVector Offset = Global[I].GetLocation() - Bounds.Origin;
		const double Back = -FVector::DotProduct(Offset,Forward)/FMath::Max(1.0,Long);
		const FVector Side(-Forward.Y,Forward.X,0);
		const double Width = FMath::Max(1.0,FMath::Min(Ext.X,Ext.Y));
		const bool bAuto = Back > .05 && Back < .90 && FMath::Abs(FVector::DotProduct(Offset,Side)) < Width*.25
			&& FMath::Abs(Offset.Z) < FMath::Max(1.0,Ext.Z)*.5;
		// Prefer posterior axial joints; never bend jaws or fin bones.
		if (!bFin && ((bNamed && Back > -.10) || bAuto) && Rest[I].GetTranslation().Size() > Long*.015)
			TailBones.Add(I);
	}
	TailBones.SetNum(FMath::Min(TailBones.Num(),6));
	UE_LOG(LogTemp, Display, TEXT("Megalodon: %d rig bones; %d procedural swimming joints; imported length %.1f cm."), Rest.Num(), TailBones.Num(), Long*2.0);
}

void AMegalodonRoamer::BeginPlay()
{
	Super::BeginPlay();
	if (!SharkMesh)
	{
		UE_LOG(LogTemp,Warning,TEXT("Megalodon: missing skeletal mesh; run setup_megalodon.py."));
		SetActorTickEnabled(false);
		return;
	}
	ConfigureRig();
	const FBoxSphereBounds Bounds = SharkMesh->GetImportedBounds();
	if (!FindRoute(static_cast<float>(Bounds.BoxExtent.Z*Scale)))
	{
		UE_LOG(LogTemp,Warning,TEXT("Megalodon: no sufficiently deep tagged seabed route found; shark hidden."));
		SetActorTickEnabled(false);
		return;
	}
	bHasRoute = true;
	bUseClip = SwimAnimation && SwimAnimation->GetSkeleton() == SharkMesh->GetSkeleton();
	USkinnedMeshComponent* Skin = bUseClip ? static_cast<USkinnedMeshComponent*>(Animated.Get()) : static_cast<USkinnedMeshComponent*>(Procedural.Get());
	if (bUseClip)
	{
		Animated->SetSkeletalMesh(SharkMesh.Get(), true);
		Animated->PlayAnimation(SwimAnimation.Get(), true);
	}
	else Procedural->SetSkinnedAssetAndUpdate(SharkMesh.Get(), true);
	// Center the imported bounds on the swimming actor even if its pivot
	// was exported near the nose or tail. The geometry stays at 18 m.
	Skin->SetRelativeScale3D(FVector(Scale));
	Skin->SetRelativeRotation(FRotator(0,MeshYaw+MeshYawCorrection,0));
	Skin->SetRelativeLocation(-FRotator(0,MeshYaw+MeshYawCorrection,0).RotateVector(Bounds.Origin*Scale));
	Skin->SetVisibility(true);
	Tick(0.0f);
	UE_LOG(LogTemp,Display,TEXT("Megalodon: roaming at %.1f m/s, %.1f m long (%s)."), CruiseSpeedMS, LengthMeters, bUseClip ? TEXT("imported swim clip") : TEXT("procedural swim"));
}

void AMegalodonRoamer::UpdatePose()
{
	if (bUseClip || TailBones.IsEmpty() || Procedural->BoneSpaceTransforms.Num() != Rest.Num()) return;
	Procedural->BoneSpaceTransforms = Rest;
	const float PerBone = TailBendDegrees / FMath::Sqrt(static_cast<float>(TailBones.Num()));
	for (int32 J = 0; J < TailBones.Num(); ++J)
	{
		const int32 I = TailBones[J];
		const float Bend = PerBone * FMath::Lerp(.45f,1.0f,static_cast<float>(J+1)/TailBones.Num())
			* FMath::Sin(Clock*2.7f - J*.75f);
		Procedural->BoneSpaceTransforms[I].SetRotation((FQuat(ParentUpAxes[I],FMath::DegreesToRadians(Bend))*Rest[I].GetRotation()).GetNormalized());
	}
	// Public pose API marks the updated local transforms dirty for skinning.
	Procedural->ResetBoneTransformByName(SharkMesh->GetRefSkeleton().GetBoneName(0));
}

void AMegalodonRoamer::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	if (!bHasRoute) return;
	const float Dt = FMath::Min(DeltaSeconds,.1f);
	Clock += Dt;
	Angle = FMath::Fmod(Angle + CruiseSpeedMS * 100.0f / RadiusCm * Dt,static_cast<float>(TWO_PI));
	FVector P = RouteCenter + FVector(FMath::Cos(Angle)*RadiusCm,FMath::Sin(Angle)*RadiusCm,FMath::Sin(Clock*.35f)*55.0f);

	// Keep the giant shark cleanly outside the submarine cabin if the pilot parks in its lane.
	FVector TargetAvoid = FVector::ZeroVector;
	if (const UWorld* World = GetWorld())
	{
		const APlayerController* PC = World->GetFirstPlayerController();
		const ASubmarinePawn* Sub = PC ? Cast<ASubmarinePawn>(PC->GetPawn()) : nullptr;
		if (Sub && !Sub->IsHidden())
		{
			const FVector SubLoc = Sub->GetActorLocation();
			const double KeepOutCm = FMath::Max(1100.0, static_cast<double>(LengthMeters) * 65.0);
			const FVector FromSub = P - SubLoc;
			const double Dist = FromSub.Size();
			if (Dist < KeepOutCm)
			{
				FVector OutDir(FromSub.X, FromSub.Y, FromSub.Z * 0.35);
				if (!OutDir.Normalize())
				{
					OutDir = FVector(FMath::Cos(Angle), FMath::Sin(Angle), 0.0);
				}
				TargetAvoid = OutDir * (KeepOutCm - Dist + 120.0);
			}
		}
	}
	SubAvoidOffset = (Dt > 0.0f) ? FMath::VInterpTo(SubAvoidOffset, TargetAvoid, Dt, 2.2f) : TargetAvoid;
	P += SubAvoidOffset;
	P.Z = FMath::Min(P.Z, -320.0);

	const float Yaw = FMath::RadiansToDegrees(Angle) + 90.0f;
	SetActorLocationAndRotation(P,FRotator(FMath::Cos(Clock*.35f)*1.0f,Yaw+FMath::Sin(Clock*2.7f)*1.5f,-5.0f+FMath::Sin(Clock*2.7f)*2.0f));
	UpdatePose();
}
