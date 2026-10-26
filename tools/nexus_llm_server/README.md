# NEXUS model server (Cloud Run)

Serves the fine-tuned GGUF (see `/mnt/project-files/ai-training`) with
llama.cpp's `llama-server`. `functions/nexus_llm.js` calls it; Gemini stays
the fallback and still handles every photo/video task.

```bash
# 1. Put the export from Unsloth here
cp ~/path/to/unsloth-export/*Q4_K_M.gguf nexus.gguf

# 2. Deploy (private service, scales to zero). The startup probe keeps
#    traffic away until /health says the model is loaded; without it Cloud Run
#    routes requests as soon as the port opens, throttles the CPU between
#    them, and every call answers 503 "Loading model".
gcloud run deploy nexus-llm --source . --region us-central1 \
  --cpu 4 --memory 4Gi --concurrency 2 --min-instances 0 --max-instances 3 \
  --timeout 120 --no-allow-unauthenticated --cpu-boost \
  --startup-probe=httpGet.path=/health,httpGet.port=8080,periodSeconds=5,failureThreshold=40,timeoutSeconds=3

# 3. Let the Cloud Functions call it (1st-gen functions run as the App Engine
#    default service account)
gcloud run services add-iam-policy-binding nexus-llm --region us-central1 \
  --member "serviceAccount:$(gcloud config get-value project)@appspot.gserviceaccount.com" \
  --role roles/run.invoker

# 4. functions/.env
#    NEXUS_LLM_URL=https://nexus-llm-xxxxx-uc.a.run.app
#    NEXUS_LLM_TASKS=workout_plan   (add ",chat" once the model stops
#                                    inventing exercise names)
# then: cd functions && npm run deploy
```

Turning it off: remove `NEXUS_LLM_URL` and redeploy the functions. Everything
goes back to Gemini.

`--min-instances 0` costs nothing while idle, but the first request after a
quiet spell waits ~10-20 s for the model to load (the workout plan then falls
back to the rule engine after 22 s). `--min-instances 1` keeps it warm at the
price of one always-on instance.
