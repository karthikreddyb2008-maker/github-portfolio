const { timingSafeEqual } = require("node:crypto");

const MODEL_ID = "bytedance/seedance-2.0/fast/text-to-video";
const MODEL_URL = `https://queue.fal.run/${MODEL_ID}`;
const QUEUE_PATH_PREFIX = "/bytedance/seedance-2.0/requests/";

const aspectRatios = new Set(["16:9", "9:16", "1:1"]);
const durations = new Set([4, 6, 8, 12]);
const resolutions = new Set(["480p", "720p"]);

const visualDirections = {
  film: "warm cinematic film color, natural contrast",
  dream: "soft dreamlike light, gentle highlights",
  noir: "monochrome, dramatic shadows",
  vivid: "vivid color, clear contrast"
};

const cameraDirections = {
  "push-in": "a slow camera push-in",
  "pull-out": "a slow camera pull-back",
  "pan-left": "a smooth camera pan to the left",
  "pan-right": "a smooth camera pan to the right",
  orbit: "a gentle camera orbit around the subject",
  static: "a locked-off static camera"
};

function sendJson(res, statusCode, data) {
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Content-Type-Options", "nosniff");
  return res.status(statusCode).json(data);
}

function isSameOrigin(req) {
  const origin = req.headers.origin;
  if (!origin) {
    return true;
  }

  const host = String(req.headers["x-forwarded-host"] || req.headers.host || "").split(",")[0].trim();
  const protocol = String(req.headers["x-forwarded-proto"] || "https").split(",")[0].trim();
  return origin === `${protocol}://${host}`;
}

function hasValidAccessCode(req, expectedCode) {
  const authorization = req.headers.authorization || "";
  const match = authorization.match(/^Bearer (.+)$/i);
  if (!match) {
    return false;
  }

  const supplied = Buffer.from(match[1]);
  const expected = Buffer.from(expectedCode);
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

function validateQueueUrl(value, requestId, kind) {
  if (typeof value !== "string") {
    return false;
  }

  let url;
  try {
    url = new URL(value);
  } catch {
    return false;
  }

  const suffix = kind === "status" ? "/status" : "";

  return url.origin === "https://queue.fal.run"
    && url.pathname === `${QUEUE_PATH_PREFIX}${requestId}${suffix}`
    && !url.search
    && !url.hash;
}

function buildModelInput(body) {
  const prompt = typeof body.prompt === "string" ? body.prompt.trim() : "";
  const negativePrompt = typeof body.negativePrompt === "string" ? body.negativePrompt.trim() : "";
  const duration = Number(body.durationSeconds);
  const seed = Number(body.seed);
  const strength = Number(body.motionStrengthPercent);

  if (!prompt || prompt.length > 1200) {
    return { error: "Write a prompt up to 1,200 characters." };
  }
  if (negativePrompt.length > 500) {
    return { error: "The avoid prompt must be 500 characters or fewer." };
  }
  if (!aspectRatios.has(body.aspectRatio)) {
    return { error: "Choose a supported frame ratio." };
  }
  if (!durations.has(duration)) {
    return { error: "Choose a supported clip length." };
  }
  if (!resolutions.has(body.resolution)) {
    return { error: "Choose 480p or 720p resolution." };
  }
  if (!Object.prototype.hasOwnProperty.call(visualDirections, body.visualMood)) {
    return { error: "Choose a supported visual mood." };
  }
  if (!Object.prototype.hasOwnProperty.call(cameraDirections, body.cameraMotion)) {
    return { error: "Choose a supported camera movement." };
  }
  if (!Number.isInteger(strength) || strength < 0 || strength > 100) {
    return { error: "Motion strength must be between 0 and 100." };
  }
  if (!Number.isSafeInteger(seed) || seed < 0 || seed > 999999999) {
    return { error: "Seed must be a whole number from 0 to 999,999,999." };
  }
  if (typeof body.generateAudio !== "boolean") {
    return { error: "Choose whether to generate synchronized audio." };
  }

  const intensity = strength < 34 ? "subtle" : strength < 68 ? "moderate" : "strong";
  const promptParts = [
    prompt,
    `Visual direction: ${visualDirections[body.visualMood]}.`,
    `Camera movement: ${cameraDirections[body.cameraMotion]}, with ${intensity} motion.`
  ];
  if (negativePrompt) {
    promptParts.push(`Avoid: ${negativePrompt}.`);
  }

  return {
    input: {
      prompt: promptParts.join(" "),
      resolution: body.resolution,
      duration: String(duration),
      aspect_ratio: body.aspectRatio,
      generate_audio: body.generateAudio,
      seed
    }
  };
}

async function fetchFalJson(url, options) {
  let response;
  try {
    response = await fetch(url, options);
  } catch {
    throw new Error("Could not reach fal.ai.");
  }

  let body;
  try {
    body = await response.json();
  } catch {
    throw new Error(`fal.ai returned an unreadable response (${response.status}).`);
  }

  if (!response.ok) {
    const detail = typeof body.detail === "string"
      ? body.detail
      : typeof body.error === "string"
        ? body.error
        : `HTTP ${response.status}`;
    throw new Error(`fal.ai rejected the request: ${detail.slice(0, 300)}`);
  }
  return body;
}

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Content-Type-Options", "nosniff");

  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return sendJson(res, 405, { error: "Use POST for this endpoint." });
  }
  if (!isSameOrigin(req)) {
    return sendJson(res, 403, { error: "Requests must come from this site." });
  }
  if (
    !process.env.FAL_KEY
    || !process.env.FRAME_LAB_ACCESS_CODE
    || process.env.FRAME_LAB_ACCESS_CODE.length < 20
    || process.env.FRAME_LAB_ACCESS_CODE.length > 256
  ) {
    return sendJson(res, 503, {
      error: "Video backend is not configured. Add FAL_KEY and a FRAME_LAB_ACCESS_CODE of 20 to 256 characters in Vercel, then redeploy."
    });
  }
  if (!hasValidAccessCode(req, process.env.FRAME_LAB_ACCESS_CODE)) {
    return sendJson(res, 401, { error: "Private access code is missing or incorrect." });
  }

  const body = req.body;
  if (!body || typeof body !== "object" || Array.isArray(body) || JSON.stringify(body).length > 12000) {
    return sendJson(res, 400, { error: "Request body must be a small JSON object." });
  }
  if (body.action === "check") {
    return sendJson(res, 200, { ready: true, model: MODEL_ID });
  }

  const authorization = { Authorization: `Key ${process.env.FAL_KEY}` };
  try {
    if (body.action === "generate") {
      const validated = buildModelInput(body);
      if (validated.error) {
        return sendJson(res, 400, { error: validated.error });
      }

      const queued = await fetchFalJson(MODEL_URL, {
        method: "POST",
        headers: {
          ...authorization,
          "Content-Type": "application/json"
        },
        body: JSON.stringify(validated.input)
      });

      const requestId = queued.request_id;
      if (
        typeof requestId !== "string"
        || !/^[a-zA-Z0-9-]{8,128}$/.test(requestId)
        || !validateQueueUrl(queued.status_url, requestId, "status")
        || !validateQueueUrl(queued.response_url, requestId, "response")
      ) {
        console.error("fal.ai returned an invalid queue response.");
        return sendJson(res, 502, { error: "fal.ai returned an invalid queue response." });
      }

      return sendJson(res, 202, {
        requestId,
        statusUrl: queued.status_url,
        responseUrl: queued.response_url,
        queuePosition: Number.isInteger(queued.queue_position) ? queued.queue_position : null
      });
    }

    if (body.action === "status") {
      const requestId = typeof body.requestId === "string" ? body.requestId : "";
      if (
        !/^[a-zA-Z0-9-]{8,128}$/.test(requestId)
        || !validateQueueUrl(body.statusUrl, requestId, "status")
        || !validateQueueUrl(body.responseUrl, requestId, "response")
      ) {
        return sendJson(res, 400, { error: "Invalid video job reference." });
      }

      const status = await fetchFalJson(body.statusUrl, { headers: authorization });
      if (status.status === "IN_QUEUE" || status.status === "IN_PROGRESS") {
        return sendJson(res, 200, {
          status: status.status,
          queuePosition: Number.isInteger(status.queue_position) ? status.queue_position : null
        });
      }
      if (status.status !== "COMPLETED") {
        return sendJson(res, 502, { error: "fal.ai returned an unsupported job status." });
      }
      if (status.error) {
        return sendJson(res, 200, {
          status: "FAILED",
          error: String(status.error).slice(0, 300)
        });
      }

      const result = await fetchFalJson(body.responseUrl, { headers: authorization });
      const videoUrl = result.video && result.video.url;
      if (typeof videoUrl !== "string") {
        return sendJson(res, 502, { error: "fal.ai completed the job without a video URL." });
      }

      let parsedVideoUrl;
      try {
        parsedVideoUrl = new URL(videoUrl);
      } catch {
        return sendJson(res, 502, { error: "fal.ai returned an invalid video URL." });
      }
      const allowedVideoHost = parsedVideoUrl.hostname === "storage.googleapis.com"
        || parsedVideoUrl.hostname === "fal.media"
        || parsedVideoUrl.hostname.endsWith(".fal.media");
      if (parsedVideoUrl.protocol !== "https:" || !allowedVideoHost) {
        return sendJson(res, 502, { error: "fal.ai returned an unsupported video URL." });
      }

      return sendJson(res, 200, {
        status: "COMPLETED",
        videoUrl: parsedVideoUrl.href,
        seed: Number.isSafeInteger(result.seed) ? result.seed : null
      });
    }

    return sendJson(res, 400, { error: "Unknown video action." });
  } catch (error) {
    console.error("fal.ai video request failed:", error instanceof Error ? error.message : "Unknown error");
    return sendJson(res, 502, {
      error: error instanceof Error ? error.message : "fal.ai video request failed."
    });
  }
};
