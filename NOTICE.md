Required Notice: Copyright 2026 Universal Everything GmbH (https://universaleverything.io)

Licensor Line of Business: SayPill, dictation software (https://github.com/universal-everything/saypill-mac)

SayPill's own code is under the PolyForm Shield License 1.0.0, see LICENSE.md.
The parts below belong to their authors and keep their own licences.

- FluidAudio, by FluidInference. Apache License 2.0. https://github.com/FluidInference/FluidAudio
- Sparkle, by Andy Matuschak, the Sparkle Project and contributors. MIT License and others, see Licenses/Sparkle.txt. https://github.com/sparkle-project/Sparkle
- llama.cpp, by the ggml authors. MIT License, see Licenses/llama.cpp.txt. https://github.com/ggml-org/llama.cpp
- Cohere Transcribe 2.0 Nano, by Cohere and Cohere Labs, converted to Core ML by FluidInference. Apache License 2.0.
  Downloaded by the app, not part of this code. An unchanged copy is in the models-1 release, and the parts only SayPill for iPhone and iPad uses are in models-2. https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano
- Parakeet Ultra, by Moondream, based on Parakeet TDT 0.6B v3 by NVIDIA, converted to Core ML by FluidInference. CC BY 4.0.
  Downloaded by the app, not part of this code. An unchanged copy is in the models-1 release. https://huggingface.co/moondream/parakeet-ultra
- TinyASR, by Telegram. Apache License 2.0. Its code is in TinySpeech/tinyasr, unchanged, and SayPill’s own part around it is in TinySpeech/src. https://github.com/dkaraush/tinyasr
  The speech models for each language are downloaded by the app if someone speaks one of them, not part of this code. They were trained with YODAS v3 (CC BY 3.0). https://huggingface.co/TelegramMessenger/TinyASR
  The download contains Silero VAD, by the Silero Team. MIT License. https://github.com/snakers4/silero-vad
- Nemotron 3 Diarization, by NVIDIA, converted to Core ML by FluidInference. OpenMDW License Agreement 1.1, see Licenses/OpenMDW-1.1.txt.
  Only in SayPill for iPhone and iPad (from version 2.0), to tell speakers apart. Downloaded by the app only if someone chooses it, not part of this code. An unchanged copy is in the models-2 release. https://huggingface.co/nvidia/Nemotron-3-Diarization
- Supertonic 3, by Supertone, converted to Core ML by FluidInference. BigScience Open RAIL-M License with use restrictions, see Licenses/OpenRAIL-M.txt.
  Downloaded by the app if reading the screen is turned on, not part of this code. https://huggingface.co/Supertone/supertonic-3
- Kokoro-82M, by hexgrad, converted to Core ML by FluidInference, with its Chinese version Kokoro-82M-v1.1-zh. Apache License 2.0.
  Downloaded by the app if it fits the languages someone speaks, not part of this code. https://huggingface.co/hexgrad/Kokoro-82M and https://huggingface.co/FluidInference/kokoro-82m-coreml
  The download contains word lists and conversions by others (Apache License 2.0, MIT License and BSD License), all named in Licenses/Kokoro.txt.
- Index-Translate 2B, by the Index team of Bilibili. Apache License 2.0.
  Downloaded by the app only if someone chooses it or a language that needs it, not part of this code. https://huggingface.co/IndexTeam/Index-Translate-2B
