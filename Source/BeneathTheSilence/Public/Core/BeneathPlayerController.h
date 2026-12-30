#pragma once

#include "CoreMinimal.h"
#include "GameFramework/PlayerController.h"
#include "BeneathPlayerController.generated.h"

UCLASS()
class BENEATHTHESILENCE_API ABeneathPlayerController : public APlayerController
{
	GENERATED_BODY()

public:
	ABeneathPlayerController();

protected:
	virtual void BeginPlay() override;
};
