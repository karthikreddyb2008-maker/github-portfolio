# Karthik Reddy Portfolio

The portfolio and Frame Lab studio are static pages. Real video generation uses a Vercel Function so the fal.ai API key stays on the server.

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
