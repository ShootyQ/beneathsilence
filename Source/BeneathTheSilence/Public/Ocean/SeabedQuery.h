#pragma once

#include "CoreMinimal.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/StaticMeshActor.h"
#include "Engine/World.h"
#include "EngineUtils.h"
#include "CollisionQueryParams.h"
#include "Engine/HitResult.h"

// Only the generated terrain, never the water mesh, ship, or decorations.
// Local bounding boxes reject other tiles before doing a complex trace.
// Cached for this phase; Phase 5.3 will rebuild these lists on streaming events.
namespace BeneathSeabed
{
	using FTiles = TArray<TWeakObjectPtr<UStaticMeshComponent>>;
	inline void Gather(UWorld* World, FTiles& Tiles)
	{
		Tiles.Reset();
		if (!World) return;
		for (TActorIterator<AStaticMeshActor> It(World); It; ++It)
			if (It->ActorHasTag(TEXT("BeneathSeabed")) && It->GetStaticMeshComponent())
				Tiles.Add(It->GetStaticMeshComponent());
	}
	inline bool Sample(const FTiles& Tiles, const FVector& P, float& Z)
	{
		bool bHit=false;
		float Highest=-22000.0f;
		const FCollisionQueryParams Params(SCENE_QUERY_STAT(BeneathTerrain),true);
		for (const auto& Weak : Tiles)
		{
			UStaticMeshComponent* Tile=Weak.Get();
			if (!Tile) continue;
			const FBox Box=Tile->Bounds.GetBox();
			if (P.X<Box.Min.X-2 || P.X>Box.Max.X+2 || P.Y<Box.Min.Y-2 || P.Y>Box.Max.Y+2) continue;
			FHitResult Hit;
			if (Tile->LineTraceComponent(Hit,FVector(P.X,P.Y,3000),FVector(P.X,P.Y,-22000),Params))
			{
				Highest=FMath::Max(Highest,static_cast<float>(Hit.ImpactPoint.Z));
				bHit=true;
			}
		}
		if (bHit) Z=Highest;
		return bHit;
	}
}
