#include "Core/BeneathPlayerController.h"

#include "Engine/Engine.h"
#include "Engine/GameViewportClient.h"
#include "UI/SOceanControlPanel.h"
#include "Widgets/SWeakWidget.h"

ABeneathPlayerController::ABeneathPlayerController()
{
	bShowMouseCursor = true;
	bEnableClickEvents = true;
	bEnableMouseOverEvents = true;
}

void ABeneathPlayerController::BeginPlay()
{
	Super::BeginPlay();

	FInputModeGameAndUI InputMode;
	InputMode.SetLockMouseToViewportBehavior(EMouseLockMode::DoNotLock);
	InputMode.SetHideCursorDuringCapture(true);
	SetInputMode(InputMode);

	if (IsLocalPlayerController() && GEngine && GEngine->GameViewport)
	{
		OceanPanelWidget = SNew(SOceanControlPanel).PlayerController(this);
		OceanPanelViewportContainer = SNew(SWeakWidget).PossiblyNullContent(OceanPanelWidget.ToSharedRef());
		GEngine->GameViewport->AddViewportWidgetContent(OceanPanelViewportContainer.ToSharedRef(), 10);
	}
}

void ABeneathPlayerController::EndPlay(const EEndPlayReason::Type EndPlayReason)
{
	if (OceanPanelViewportContainer.IsValid() && GEngine && GEngine->GameViewport)
	{
		GEngine->GameViewport->RemoveViewportWidgetContent(OceanPanelViewportContainer.ToSharedRef());
	}
	OceanPanelViewportContainer.Reset();
	OceanPanelWidget.Reset();

	Super::EndPlay(EndPlayReason);
}
