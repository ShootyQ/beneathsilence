#include "Core/BeneathGameMode.h"

#include "Core/BeneathPlayerController.h"
#include "Ship/ResearchShip.h"
#include "UI/BeneathHUD.h"

ABeneathGameMode::ABeneathGameMode()
{
	DefaultPawnClass = AResearchShip::StaticClass();
	PlayerControllerClass = ABeneathPlayerController::StaticClass();
	HUDClass = ABeneathHUD::StaticClass();
}
