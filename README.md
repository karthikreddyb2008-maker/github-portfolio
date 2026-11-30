# Karthik Reddy Portfolio

The portfolio and Frame Lab studio are static pages. Real video generation uses a Vercel Function so the fal.ai API key stays on the server.

## Free local video generation

On Windows, Frame Lab can run the open-source Wan2.1 1.3B text-to-video model on your own NVIDIA GPU. This local option does not use fal.ai, an access code, or a paid generation API. It is separate from the Vercel setup below.

The one-time setup downloads about 5.2 GB of pinned engine and model files from [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) and Hugging Face. It verifies each download against its SHA-256 checksum and stores everything in the ignored `.local-engine/` folder. No files are downloaded until you run the setup script.

From the repository folder in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-local-video.ps1
powershell -ExecutionPolicy Bypass -File .\start-local-video.ps1
```

Keep the second PowerShell window open, then visit <http://127.0.0.1:1234/>. The server binds to loopback only. The first generation loads the model and can take several minutes; local rendering is slow and may fail if your system runs out of GPU or system memory.

The launcher uses CPU offload and low-memory settings, but they do **not** guarantee this will fit on a 6 GB RTX 3050. Local generation is experimental; output is limited to a short 480p clip without audio. GitHub Pages cannot use your computer's GPU, so use the local URL above for this option.

The `stable-diffusion.cpp` engine is MIT-licensed. The selected quantized Wan model and companion files are distributed under Apache-2.0 terms; read the upstream [model repository](https://huggingface.co/off-grid-ai/Wan2.1-T2V-1.3B-GGUF) and [companion files repository](https://huggingface.co/off-grid-ai/Video-Companions-GGUF) for notices and license details.

## Enable real video generation

1. Create a fal.ai account and an API key for the `bytedance/seedance-2.0/fast/text-to-video` model. Review the current [model details and pricing](https://fal.ai/docs/model-api-reference/video-generation-api/bytedance-seedance-2.0-fast.md).
2. Import this GitHub repository into Vercel. Use the `Other` framework preset and deploy the repository root. Vercel detects `api/video.js` as a server function.
3. In the Vercel project settings, add these environment variables for the Production environment:
   - `FAL_KEY`: your fal.ai API key.
   - `FRAME_LAB_ACCESS_CODE`: a private random code 20–256 characters long.
4. Redeploy after saving the environment variables.
5. Open `/studio.html` on the Vercel deployment, enter the access code, and confirm the billing prompt before generating.

Keep both values private. Never put them in HTML, JavaScript, GitHub Pages, or chat. Consider enabling Vercel Deployment Protection as an additional privacy layer. Generation is billed by fal.ai; usage is subject to your provider account and current model pricing.

The existing GitHub Pages URL remains a static portfolio and cannot run `/api/video`. Use the Vercel deployment URL for real generation.

## Security and model behavior

- The API key is read only from the Vercel `FAL_KEY` environment variable.
- The server checks same-origin requests and requires the private access code for status and generation requests.
- The studio uses the fal.ai queue API; video jobs continue while the page polls their status.
- Camera movement, visual mood, and the optional avoid prompt are translated into prompt text. The model controls its output frame rate.
- The local reference image is not uploaded or sent to the text-to-video model.
- The JSON download contains generation settings only, never the API key or access code.
