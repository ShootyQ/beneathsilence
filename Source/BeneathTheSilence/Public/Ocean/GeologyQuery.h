#pragma once
#include "CoreMinimal.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/StaticMeshActor.h"
#include "EngineUtils.h"
#include "Engine/World.h"
#include "Engine/HitResult.h"
#include "CollisionShape.h"

// Keep architecture independent of the vertical sand-height query.
// Overhangs and ceilings must never become the "seafloor."
namespace BeneathGeology
{
	using FSolids = TArray<TWeakObjectPtr<UStaticMeshComponent>>;
	inline void Gather(UWorld* World, FSolids& Out)
	{
		Out.Reset();
		if (!World) return;
		for (TActorIterator<AStaticMeshActor> It(World); It; ++It)
			if (It->ActorHasTag(TEXT("BeneathGeologySolid")) && It->GetStaticMeshComponent())
				Out.Add(It->GetStaticMeshComponent());
	}

	inline bool BlocksHull(const FSolids& Rocks, const FVector& Start, const FVector& End,
		const FQuat& HullRotation)
	{
		if (Rocks.IsEmpty() || Start.Equals(End,0.01)) return false;
		// 4 m long, 2.1 m diameter capsule approximates the cockpit/sub hull.
		// UE capsules are Z-up; rotate their axis into the sub's local X.
		const FCollisionShape Shape = FCollisionShape::MakeCapsule(105.0f,200.0f);
		const FQuat Rotation = HullRotation * FQuat(FVector::RightVector,PI*.5f);
		FBox Path(ForceInit);
		Path += Start;
		Path += End;
		Path = Path.ExpandBy(205.0);
		for (const auto& Weak : Rocks)
		{
			UStaticMeshComponent* Rock=Weak.Get();
			if (!Rock || !Path.Intersect(Rock->Bounds.GetBox())) continue;
			FHitResult Hit;
			if (!Rock->SweepComponent(Hit,Start,End,Rotation,Shape,true)) continue;
			// A pre-existing overlap must allow reversing away rather than
			// permanently pinning the submarine inside the collision surface.
			if (Hit.bStartPenetrating && FVector::DotProduct(End-Start,Hit.Normal)>0.0) continue;
			return true;
		}
		return false;
	}

	inline bool OverlapsBounds(const FSolids& Rocks,const FVector& P,const FVector& Extent)
	{
		const FBox Query(P-Extent,P+Extent);
		for (const auto& Weak : Rocks)
			if (const UStaticMeshComponent* Rock=Weak.Get())
				if (Query.Intersect(Rock->Bounds.GetBox())) return true;
		return false;
	}
}
