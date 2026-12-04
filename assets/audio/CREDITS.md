# Audio credits

- The Fallout Forecast theme, bass pulse, storm and boss layers, and airdrop touchdown are original synthesized audio. Regenerate them with `tools/audio/gen_forecast_score.py`.
- `thunder.wav` and `thunder_web.wav` use [big thunder clap by seth-m](https://freesound.org/people/seth-m/sounds/458015/) ([CC0](https://creativecommons.org/publicdomain/zero/1.0/)). The recording was trimmed, faded, and high-pass filtered, then re-mastered by `tools/audio/master_thunder.py` (midrange lift, parallel compression, a synthesized crack on the strike, loudness-normalised) so it reads on phone and laptop speakers. The Web mix is mono with more midrange for small speakers.
- Sound effects by Kenney (CC0). [Kenney assets](https://kenney.nl/assets)
- Firearm reports, item handling, workbench upgrade cues, and weapon deployment and blast cues are original synthesized audio. Regenerate them with `tools/audio/gen_gun_sfx.py` and `tools/audio/gen_inventory_sfx.py`.
- Rain, wind, the gated Downpour drum, weather bulletins, infected warnings, shield dome and decon spray synthesized for Fallout Forecast. Regenerate the storm and hazard cues with `tools/audio/gen_storm_sfx.py`.
- Cassette transport sounds synthesized for Fallout Forecast. Regenerate them with `tools/audio/gen_vcr_sfx.py`.
- Team ping radio cues synthesized for Fallout Forecast. Regenerate them with `tools/audio/gen_ping_sfx.py`.
- Weather infected and incoming-group cues synthesized for Fallout Forecast. Regenerate them with `tools/audio/gen_weather_enemy_sfx.py`.
- Suit exposure cues (Geiger tick, acid sizzle and puddle bubbling loops, suit-seal relief hiss) synthesized for Fallout Forecast. Regenerate them with `tools/audio/gen_exposure_sfx.py`.
- First-run training cues (emergency-broadcast siren, dispatcher radio squelch, decon shower hiss) synthesized for Fallout Forecast. Regenerate them with `tools/audio/gen_onboarding_sfx.py`.
- Acid puddle hiss loop synthesized for Fallout Forecast. Regenerate it with `tools/audio/gen_puddle_sfx.py`.
- **Marge Kowalski (PLACEHOLDER):** Rendered offline with [Chatterbox-Turbo ONNX](https://huggingface.co/ResembleAI/chatterbox-turbo-ONNX) by Resemble AI ([MIT](https://huggingface.co/ResembleAI/chatterbox-turbo-ONNX)), conditioned on `tools/dispatch/marge_ref.ogg` (generated offline from [Kokoro-82M v1.0](https://huggingface.co/hexgrad/Kokoro-82M), Apache-2.0, blended from 70% `af_heart` and 30% `af_kore`). Record against `tools/dispatch/script.csv` and use the same `<cue>_<take>.wav` names to replace the synthetic source takes. `tools/dispatch/gen_tts.py` renders the expressive takes offline, `tools/audio/radio_fx.py` masters the takes and synthesizes the radio effects, and `tools/dispatch/gen_catalog.py` refreshes the runtime table.
