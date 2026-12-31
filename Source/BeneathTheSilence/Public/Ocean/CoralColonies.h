#pragma once
#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "CoralColonies.generated.h"

class UStaticMesh;
class UInstancedStaticMeshComponent;
class USceneComponent;
class UMaterialInterface;
class UMaterialInstanceDynamic;

UCLASS()
class BENEATHTHESILENCE_API ACoralColonies : public AActor
{
	GENERATED_BODY()
public:
	ACoralColonies();
	virtual void Tick(float DeltaSeconds) override;

	// Optional animated material overrides indexed like CoralMeshes.
	UPROPERTY(EditAnywhere, Category="Coral")
	TArray<TObjectPtr<UMaterialInterface>> SwayMaterials;

	UPROPERTY(EditAnywhere, Category="Coral")
	TArray<TObjectPtr<UStaticMesh>> CoralMeshes;

	UPROPERTY(EditAnywhere, Category="Coral", meta=(ClampMin="100",ClampMax="18000"))
	int32 MaxInstances = 11000;

	UPROPERTY(EditAnywhere, Category="Coral", meta=(ClampMin="0.25",ClampMax="2"))
	float ColonyDensity = 1.35f;

	UPROPERTY(EditAnywhere, Category="Coral", meta=(ClampMin="2000",ClampMax="30000"))
	int32 CullDistanceCm = 22000;

protected:
	virtual void BeginPlay() override;

private:
	UPROPERTY(Transient)
	TArray<TObjectPtr<UMaterialInstanceDynamic>> SwayMIDs;
	struct FFlexibleBatch
	{
		int32 Species;
		FVector LocalBase;
		TArray<FTransform> Rest;
		TArray<uint8> Moving;
	};
	TArray<FFlexibleBatch> Flexible;
	double MotionTime = 0.;
	float LastSway = -1.f;
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<USceneComponent> SceneRoot;
	UPROPERTY(Transient)
	TArray<TObjectPtr<UInstancedStaticMeshComponent>> Batches;
};
