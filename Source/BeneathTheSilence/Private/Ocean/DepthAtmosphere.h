#pragma once

// Art direction in metres. Shared by camera, fog, reef fill and shafts.
// Keep anchors in ascending order. No engine dependency for offline testing.
namespace BTSDepth
{
	struct Profile
	{
		float Sun, Ambient, Haze, Red, Green, Blue;
	};

	struct Anchor { float Metres; Profile Value; };
	inline constexpr Anchor Anchors[] = {
		// m     sun    ambient haze   daytime scattered RGB
		{  0.f, {1.f,   1.f,    0.f,   .110f, .595f, .735f}},
		{ 15.f, {.96f,  .99f,   .025f, .087f, .520f, .745f}},
		{ 40.f, {.60f,  .78f,   .14f,  .038f, .286f, .610f}},
		{ 80.f, {.025f, .39f,   .34f,  .016f, .113f, .327f}},
		{200.f, {0.f,   .088f,  .66f,  .004f, .027f, .087f}},
		{500.f, {0.f,   .004f,  1.f,   .001f, .002f, .006f}}
	};

	inline Profile Evaluate(float Metres)
	{
		const Anchor* Prev=&Anchors[0];
		if (Metres<=Prev->Metres) return Prev->Value;
		for (const Anchor& Next : Anchors)
		{
			if (Metres<=Next.Metres)
			{
				const float T=(Metres-Prev->Metres)/(Next.Metres-Prev->Metres);
				const float W=T*T*(3.f-2.f*T);
				auto Blend=[W](float A,float B){ return A+(B-A)*W; };
				const Profile& A=Prev->Value;
				const Profile& B=Next.Value;
				return {Blend(A.Sun,B.Sun),Blend(A.Ambient,B.Ambient),Blend(A.Haze,B.Haze),
					Blend(A.Red,B.Red),Blend(A.Green,B.Green),Blend(A.Blue,B.Blue)};
			}
			Prev=&Next;
		}
		return Prev->Value;
	}
}
