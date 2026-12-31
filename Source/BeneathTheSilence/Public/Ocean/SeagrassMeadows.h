#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "SeagrassMeadows.generated.h"

class UStaticMesh;
class UHierarchicalInstancedStaticMeshComponent;
class USceneComponent;
class UMaterialInterface;
class UMaterialInstanceDynamic;

UCLASS()
class BENEATHTHESILENCE_API ASeagrassMeadows : public AActor
{
	GENERATED_BODY()

public:
	ASeagrassMeadows();
	virtual void Tick(float DeltaSeconds) override;

	UPROPERTY(EditAnywhere, Category = "Seagrass")
	TArray<TObjectPtr<UStaticMesh>> GrassMeshes;

	// Optional GPU sway material overrides indexed like GrassMeshes.
	UPROPERTY(EditAnywhere, Category = "Seagrass")
	TArray<TObjectPtr<UMaterialInterface>> SwayMaterials;

	UPROPERTY(EditAnywhere, Category = "Seagrass", meta = (ClampMin = "100", ClampMax = "20000"))
	int32 MaxInstances = 6750;

	UPROPERTY(EditAnywhere, Category = "Seagrass", meta = (ClampMin = "0.25", ClampMax = "3.5"))
	float MeadowDensity = 1.72f;

	UPROPERTY(EditAnywhere, Category = "Seagrass", meta = (ClampMin = "2000", ClampMax = "28000"))
	int32 CullDistanceCm = 14000;

	UPROPERTY(EditAnywhere, Category = "Seagrass", meta = (ClampMin = "-6000", ClampMax = "-100"))
	float MinDepthCm = -220.f;

	UPROPERTY(EditAnywhere, Category = "Seagrass", meta = (ClampMin = "-8000", ClampMax = "-300"))
	float MaxDepthCm = -2400.f;

protected:
	virtual void BeginPlay() override;

private:
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<USceneComponent> SceneRoot;

	UPROPERTY(Transient)
	TArray<TObjectPtr<UHierarchicalInstancedStaticMeshComponent>> Batches;

	UPROPERTY(Transient)
	TArray<TObjectPtr<UMaterialInstanceDynamic>> SwayMIDs;

	float LastSwayGain = -1.f;
};
