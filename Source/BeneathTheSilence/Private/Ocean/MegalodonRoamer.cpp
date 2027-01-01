#include "Ocean/MegalodonRoamer.h"
#include "Components/SceneComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/PoseableMeshComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/SkeletalMesh.h"
#include "Engine/StaticMesh.h"
#include "Animation/AnimSequence.h"
#include "Animation/Skeleton.h"
#include "GameFramework/PlayerController.h"
#include "Materials/MaterialInstanceDynamic.h"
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
		Comp->SetLightingChannels(true, false, true); // same existing shelf fish daylight
		Comp->SetVisibility(false);
	}
	StaticBody = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("StaticShark"));
	StaticBody->SetupAttachment(Root);
	StaticBody->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	StaticBody->SetGenerateOverlapEvents(false);
	StaticBody->SetCastShadow(false);
	StaticBody->SetLightingChannels(true, false, true);
	StaticBody->SetBoundsScale(1.45f);
	StaticBody->SetVisibility(false);
}

bool AMegalodonRoamer::FindRoute(float HalfHeightCm)
{
	BeneathSeabed::Gather(GetWorld(), CachedFloors);
	BeneathGeology::Gather(GetWorld(), CachedRocks);

	const FVector Origin = GetActorLocation();
	const float WaterMargin = FMath::Max(600.0f, HalfHeightCm + 220.0f);
	const float CandidateDepths[] = { WaterMargin + 200.0f, WaterMargin + 550.0f, WaterMargin + 950.0f };
	const float Footprint = LengthMeters * 45.0f;

	// Prefer a scenic patrol close enough to the starter reefs that the player actually encounters it.
	const float CenterDistances[] = { 3400.0f, 5200.0f, 7400.0f, 10500.0f, 14500.0f, 19500.0f };
	const float Radii[] = { 3200.0f, 4000.0f, 2400.0f };

	if (!CachedFloors.IsEmpty())
	{
		for (float Depth : CandidateDepths)
		{
			const float NeedFloor = -(Depth + HalfHeightCm + 180.0f);
			for (float Distance : CenterDistances)
			{
				for (int32 Dir = 0; Dir < 16; ++Dir)
				{
					const float A = Dir * TWO_PI / 16.0f;
					const FVector Center = FVector(Origin.X, Origin.Y, -Depth) + FVector(FMath::Cos(A) * Distance, FMath::Sin(A) * Distance, 0.0);
					for (float R : Radii)
					{
						bool bSafe = true;
						for (int32 I = 0; I < 36 && bSafe; ++I)
						{
							const float T = I * TWO_PI / 36.0f;
							const FVector Radial(FMath::Cos(T), FMath::Sin(T), 0.0);
							const FVector Tangent(-Radial.Y, Radial.X, 0.0);
							const FVector P = Center + Radial * R;
							for (const FVector& Test : { P, P + Tangent * Footprint, P - Tangent * Footprint })
							{
								float Floor = 0.0f;
								if (!BeneathSeabed::Sample(CachedFloors, Test, Floor) || Floor > NeedFloor ||
									BeneathGeology::OverlapsBounds(CachedRocks, Test, FVector(240.0, 240.0, HalfHeightCm + 140.0)))
								{
									bSafe = false;
									break;
								}
							}
						}
						if (!bSafe) continue;
						RadiusCm = R;
						RouteCenter = Center;
						// Begin on the near side, cruising tangentially past the starter reefs.
						Angle = FMath::Atan2(Origin.Y - Center.Y, Origin.X - Center.X);
						return true;
					}
				}
			}
		}
	}

	// Never hide the Megalodon if custom reef placements interrupt every rigid circle:
	// pick the deepest open-water spot near the starter reefs and let Tick glide around rocks/floor.
	FVector BestCenter = FVector(Origin.X + 5800.0, Origin.Y + 1800.0, -1050.0);
	float DeepestFloor = 0.0f;
	for (int32 Dir = 0; Dir < 16; ++Dir)
	{
		const float A = Dir * TWO_PI / 16.0f;
		for (float Dist : { 4500.0f, 7500.0f, 11000.0f })
		{
			const FVector Probe(Origin.X + FMath::Cos(A) * Dist, Origin.Y + FMath::Sin(A) * Dist, 0.0);
			float Floor = 0.0f;
			if (BeneathSeabed::Sample(CachedFloors, Probe, Floor) && Floor < DeepestFloor)
			{
				DeepestFloor = Floor;
				const float TargetZ = FMath::Clamp(Floor * 0.55f, -1800.0f, -850.0f);
				BestCenter = FVector(Probe.X, Probe.Y, TargetZ);
			}
		}
	}
	RouteCenter = BestCenter;
	RadiusCm = 3600.0f;
	Angle = FMath::Atan2(Origin.Y - RouteCenter.Y, Origin.X - RouteCenter.X);
	UE_LOG(LogTemp, Display, TEXT("Megalodon: using adaptive patrol loop around (%.0f, %.0f, %.0f) R=%.0f cm."),
		RouteCenter.X, RouteCenter.Y, RouteCenter.Z, RadiusCm);
	return true;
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
	const double Long = FMath::Max(Ext.X, Ext.Y);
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
	if (FMath::Abs(FVector::DotProduct(Hint, Forward)) > Long * .12)
	{
		if (FVector::DotProduct(Hint, Forward) < 0) Forward *= -1;
	}
	else UE_LOG(LogTemp, Warning, TEXT("Megalodon: nose direction uncertain; adjust Mesh Yaw Correction by 180 if backwards."));
	MeshYaw = -FMath::RadiansToDegrees(FMath::Atan2(Forward.Y, Forward.X));
	Scale = LengthMeters * 100.0f / FMath::Max(1.0, Long * 2.0);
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
		const double Back = -FVector::DotProduct(Offset, Forward) / FMath::Max(1.0, Long);
		const FVector Side(-Forward.Y, Forward.X, 0);
		const double Width = FMath::Max(1.0, FMath::Min(Ext.X, Ext.Y));
		const bool bAuto = Back > .05 && Back < .90 && FMath::Abs(FVector::DotProduct(Offset, Side)) < Width * .25
			&& FMath::Abs(Offset.Z) < FMath::Max(1.0, Ext.Z) * .5;
		// Prefer posterior axial joints; never bend jaws or fin bones.
		if (!bFin && ((bNamed && Back > -.10) || bAuto) && Rest[I].GetTranslation().Size() > Long * .015)
			TailBones.Add(I);
	}
	TailBones.SetNum(FMath::Min(TailBones.Num(), 6));
	UE_LOG(LogTemp, Display, TEXT("Megalodon: %d rig bones; %d procedural swimming joints; imported length %.1f cm."), Rest.Num(), TailBones.Num(), Long * 2.0);
}

void AMegalodonRoamer::BeginPlay()
{
	Super::BeginPlay();

	if (SharkMesh)
	{
		bUseStatic = false;
		ConfigureRig();
		const FBoxSphereBounds Bounds = SharkMesh->GetImportedBounds();
		HalfHeightCmCached = static_cast<float>(Bounds.BoxExtent.Z * Scale);
		FindRoute(HalfHeightCmCached);
		bHasRoute = true;
		bUseClip = SwimAnimation && SwimAnimation->GetSkeleton() == SharkMesh->GetSkeleton();
		USkinnedMeshComponent* Skin = bUseClip ? static_cast<USkinnedMeshComponent*>(Animated.Get()) : static_cast<USkinnedMeshComponent*>(Procedural.Get());
		if (bUseClip)
		{
			Animated->SetSkeletalMesh(SharkMesh.Get(), true);
			Animated->PlayAnimation(SwimAnimation.Get(), true);
		}
		else Procedural->SetSkinnedAssetAndUpdate(SharkMesh.Get(), true);
		Skin->SetRelativeScale3D(FVector(Scale));
		Skin->SetRelativeRotation(FRotator(0, MeshYaw + MeshYawCorrection, 0));
		Skin->SetRelativeLocation(-FRotator(0, MeshYaw + MeshYawCorrection, 0).RotateVector(Bounds.Origin * Scale));
		Skin->SetVisibility(true);
	}
	else if (StaticSharkMesh)
	{
		bUseStatic = true;
		const FBox Box = StaticSharkMesh->GetBoundingBox();
		const FVector Ext = Box.GetExtent();
		const double Long = FMath::Max(Ext.X, Ext.Y);
		// mgladon.glb nose points along -X in glTF (+180 deg maps -X nose to UE +X forward).
		MeshYaw = (Ext.X >= Ext.Y) ? 180.0f : 90.0f;
		Scale = LengthMeters * 100.0f / FMath::Max(1.0, Long * 2.0);
		HalfHeightCmCached = static_cast<float>(Ext.Z * Scale);
		FindRoute(HalfHeightCmCached);
		bHasRoute = true;

		StaticBody->SetStaticMesh(StaticSharkMesh.Get());
		StaticBody->SetRelativeScale3D(FVector(Scale));
		StaticBody->SetRelativeRotation(FRotator(0.0f, MeshYaw + MeshYawCorrection, 0.0f));
		StaticBody->SetRelativeLocation(-FRotator(0.0f, MeshYaw + MeshYawCorrection, 0.0f).RotateVector(Box.GetCenter() * Scale));
		StaticBody->SetVisibility(true);

		if (UMaterialInterface* BaseMat = StaticSharkMesh->GetMaterial(0))
		{
			SwimMID = StaticBody->CreateDynamicMaterialInstance(0, BaseMat);
			if (SwimMID)
			{
				SwimMID->SetScalarParameterValue(TEXT("HalfLength"), LengthMeters * 50.0f);
			}
		}
	}
	else
	{
		UE_LOG(LogTemp, Warning, TEXT("Megalodon: missing mesh; run Tools/UE5/setup_megalodon.py."));
		SetActorTickEnabled(false);
		return;
	}

	Tick(0.0f);
	UE_LOG(LogTemp, Display, TEXT("Megalodon: patrolling at %.1f m/s, %.1f m long (%s), center=(%.0f, %.0f, %.0f), R=%.0f m."),
		CruiseSpeedMS, LengthMeters,
		bUseStatic ? TEXT("static GPU swim") : (bUseClip ? TEXT("imported swim clip") : TEXT("procedural swim")),
		RouteCenter.X, RouteCenter.Y, RouteCenter.Z, RadiusCm * 0.01f);
}

void AMegalodonRoamer::UpdatePose()
{
	if (bUseStatic || bUseClip || TailBones.IsEmpty() || Procedural->BoneSpaceTransforms.Num() != Rest.Num()) return;
	Procedural->BoneSpaceTransforms = Rest;
	const float PerBone = TailBendDegrees / FMath::Sqrt(static_cast<float>(TailBones.Num()));
	for (int32 J = 0; J < TailBones.Num(); ++J)
	{
		const int32 I = TailBones[J];
		const float Bend = PerBone * FMath::Lerp(.45f, 1.0f, static_cast<float>(J + 1) / TailBones.Num())
			* FMath::Sin(Clock * 2.7f - J * .75f);
		Procedural->BoneSpaceTransforms[I].SetRotation((FQuat(ParentUpAxes[I], FMath::DegreesToRadians(Bend)) * Rest[I].GetRotation()).GetNormalized());
	}
	// Public pose API marks the updated local transforms dirty for skinning.
	Procedural->ResetBoneTransformByName(SharkMesh->GetRefSkeleton().GetBoneName(0));
}

void AMegalodonRoamer::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	if (!bHasRoute) return;
	const float Dt = FMath::Min(DeltaSeconds, .1f);
	Clock += Dt;
	Angle = FMath::Fmod(Angle + CruiseSpeedMS * 100.0f / RadiusCm * Dt, static_cast<float>(TWO_PI));
	FVector P = RouteCenter + FVector(FMath::Cos(Angle) * RadiusCm, FMath::Sin(Angle) * RadiusCm, FMath::Sin(Clock * .35f) * 65.0f);

	// Keep the giant shark cleanly outside the submarine cabin and clear of reef rocks/seabed.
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
				TargetAvoid += OutDir * (KeepOutCm - Dist + 120.0);
			}
		}
	}

	// Gently lift or glide sideways if a custom-placed reef rock sits on the patrol loop.
	const FBox SharkQuery(P - FVector(320.0, 320.0, HalfHeightCmCached + 140.0), P + FVector(320.0, 320.0, HalfHeightCmCached + 140.0));
	for (const auto& WeakRock : CachedRocks)
	{
		if (const UStaticMeshComponent* Rock = WeakRock.Get())
		{
			const FBox RockBox = Rock->Bounds.GetBox();
			if (SharkQuery.Intersect(RockBox))
			{
				FVector Push = P - RockBox.GetCenter();
				Push.Z = FMath::Max(Push.Z, 180.0);
				if (Push.Normalize())
				{
					TargetAvoid += Push * 420.0;
				}
				break;
			}
		}
	}

	AvoidOffset = (Dt > 0.0f) ? FMath::VInterpTo(AvoidOffset, TargetAvoid, Dt, 2.0f) : TargetAvoid;
	P += AvoidOffset;

	// Hold safe clearance above local seabed and below the ocean surface.
	float FloorZ = 0.0f;
	if (BeneathSeabed::Sample(CachedFloors, P, FloorZ))
	{
		P.Z = FMath::Max(P.Z, static_cast<double>(FloorZ + HalfHeightCmCached + 180.0f));
	}
	P.Z = FMath::Min(P.Z, -400.0);

	const float Yaw = FMath::RadiansToDegrees(Angle) + 90.0f;
	const FRotator SharkRot(
		FMath::Cos(Clock * .35f) * 1.4f,
		Yaw + FMath::Sin(Clock * 2.7f) * 2.2f,
		-5.0f + FMath::Sin(Clock * 2.7f) * 2.5f);
	SetActorLocationAndRotation(P, SharkRot);

	if (bUseStatic && SwimMID)
	{
		const FVector Fwd = SharkRot.Vector();
		SwimMID->SetVectorParameterValue(TEXT("SharkOrigin"), FLinearColor(P.X, P.Y, P.Z, 1.0f));
		SwimMID->SetVectorParameterValue(TEXT("SharkForward"), FLinearColor(Fwd.X, Fwd.Y, Fwd.Z, 0.0f));
	}
	else
	{
		UpdatePose();
	}
}
