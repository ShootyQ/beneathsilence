#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "ShelfLife.generated.h"

class UInstancedStaticMeshComponent;
class UStaticMeshComponent;
class UStaticMesh;
class UMaterialInterface;
class UMaterialInstanceDynamic;
class UDirectionalLightComponent;
class USceneComponent;

/** Fish schools and soft, camera-independent underwater light ribbons. */
UCLASS()
class BENEATHTHESILENCE_API AShelfLife : public AActor
{
	GENERATED_BODY()
public:
	AShelfLife();
	virtual void Tick(float DeltaSeconds) override;

	// Fixed order: tang, idol, clownfish, butterfly, dragonet, lionfish, shark, barracuda.
	UPROPERTY(EditAnywhere, Category="Shelf Life")
	TArray<TObjectPtr<UStaticMesh>> FishMeshes;

	// Simple color-only materials provide an editor-selectable diagnostic fallback.
	UPROPERTY(EditAnywhere, Category="Shelf Life")
	TArray<TObjectPtr<UMaterialInterface>> FishColorFallbacks;

	UPROPERTY(EditAnywhere, Category="Shelf Life")
	bool bUseGpuFishBend = true;

	UPROPERTY(EditAnywhere, Category="Shelf Life")
	TObjectPtr<UMaterialInterface> SunRayMaterial;

	UPROPERTY(EditAnywhere, Category="Shelf Life", meta=(ClampMin="0.0", ClampMax="0.42"))
	float RayStrength = 0.34f;

	UPROPERTY(EditAnywhere, Category="Shelf Life")
	TObjectPtr<UMaterialInterface> PlanktonMaterial;

protected:
	virtual void BeginPlay() override;

private:
	struct FFish
	{
		FVector Offset = FVector::ZeroVector;
		float Scale = 1.0f;
		float Phase = 0.0f;
	};
	struct FSchool
	{
		int32 Species = 0;
		FVector Home = FVector::ZeroVector;
		FVector Center = FVector::ZeroVector;
		FVector Avoid = FVector::ZeroVector;
		float Angle = 0.0f;
		float Radius = 0.0f;
		float Speed = 0.0f;
		float Altitude = 0.0f;
		TArray<FFish> Fish;
	};
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<USceneComponent> SceneRoot;
	UPROPERTY(Transient)
	TArray<TObjectPtr<UInstancedStaticMeshComponent>> Batches;
	UPROPERTY(Transient)
	TObjectPtr<UInstancedStaticMeshComponent> Rays;
	UPROPERTY(Transient)
	TObjectPtr<UInstancedStaticMeshComponent> MarineSnow;
	UPROPERTY(Transient)
	TObjectPtr<UMaterialInstanceDynamic> RayMID;
	UPROPERTY(Transient)
	TArray<TObjectPtr<UMaterialInstanceDynamic>> FishMIDs;
	FVector2D LastRaySlope = FVector2D(-9.0,-9.0);
	TArray<TWeakObjectPtr<UStaticMeshComponent>> RayRocks;
	FIntPoint LastRayCell = FIntPoint(MAX_int32, MAX_int32);
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<UDirectionalLightComponent> FishDaylight;
	UPROPERTY(Transient)
	TArray<TWeakObjectPtr<UStaticMeshComponent>> Floors;
	TArray<FVector> HabitatCenters;
	TArray<FVector> FishReefHomes;
	TArray<FSchool> Schools;
	TArray<TArray<FTransform>> BatchTransforms;
	TArray<TArray<FTransform>> PreviousTransforms;
	TArray<TArray<FTransform>> DisplayTransforms;
	TArray<float> MeshYawOffsets;
	struct FBeamVolume
	{
		FVector Top, Axis;
		double Length, Radius;
	};
	TArray<FBeamVolume> BeamVolumes;
	TArray<FTransform> DriftTransforms;
	double DriftSeconds = 0.;
	float BeamIllumination = 0.f;
	float SimTime = 0.0f;
	float Accumulator = 0.0f;

	bool FloorHeight(const FVector& At, float& Z) const;
	void BuildSchools();
	void BuildRays();
	void UpdateRayField(const FVector& Observer, const FVector2D& Slope);
	void BuildMarineSnow();
	void UpdateMarineSnow(const FVector& Observer, bool bSubmerged);
	void Simulate(float Dt, const FVector& Observer, bool bSubmerged);
	void RenderFish(float Alpha, const FVector& Observer, bool bAvoidSub);
	void UpdateLight(float Daylight, float Depth, bool bSubmerged);
};
