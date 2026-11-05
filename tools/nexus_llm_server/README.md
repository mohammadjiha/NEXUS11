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
  --cpu 8 --memory 6Gi --concurrency 1 --min-instances 0 --max-instances 2 \
  --timeout 120 --no-allow-unauthenticated --cpu-boost \
  --startup-probe=httpGet.path=/health,httpGet.port=8080,periodSeconds=5,failureThreshold=40,timeoutSeconds=3

# 3. Let the Cloud Functions call it (1st-gen functions run as the App Engine
#    default service account)
gcloud run services add-iam-policy-binding nexus-llm --region us-central1 \
  --member "serviceAccount:$(gcloud config get-value project)@appspot.gserviceaccount.com" \
  --role roles/run.invoker

# 4. functions/.env
#    NEXUS_LLM_URL=https://nexus-llm-xxxxx-uc.a.run.app
#    NEXUS_LLM_TASKS=workout_plan,chat   (chat: general coaching only;
#                                         exercise and food questions stay on Gemini)
# then: cd functions && npm run deploy
```

Turning it off: remove `NEXUS_LLM_URL` and redeploy the functions. Everything
goes back to Gemini.

The plan setup's coach tip («المدرب الذكي» on «كم يوم تتمرن في الأسبوع؟»)
calls `geminiChat` with `ownModelOnly: true`: only this model writes it, on
whenever `NEXUS_LLM_URL` is set (whatever `NEXUS_LLM_TASKS` says), with a
25 s limit. When it is off or fails the app shows its built-in sentence.

Speed (Qwen3.5-2B v4 q4_k_m, 10 held-out plans with the full setup prompt):
32-44 s on 6 vCPU and still 31-52 s on 8 (`-t 8`), so the function gives
the model 55 s before it asks Gemini and the app waits 70 s for a plan.
v5 (the same model trained on 117 more "hard" players) took 20-39 s on 8
and passed 8/10 in `test_v5_server.py`.
v6 is v5 with the meal plans redone: the app's new prompt (Jordan food list
with prices, targets worked out by the app, a middle-income budget) and the
model answers food ids and grams only. Deploy it next to the live revision,
test it, then move the traffic:

```bash
gcloud run deploy nexus-llm --source . ...the flags above... --no-traffic --tag test6
python3 test_v6_server.py        # meals and workout plans on test6
gcloud run services update-traffic nexus-llm --region us-central1 --to-tags test6=100
```
and add `nutrition_plan` to `NEXUS_LLM_TASKS` so the meal plans go to it.
v6 scored 5/10 meals and 4/10 workout plans (v5: 8/10), so it never got
traffic. v7 keeps training v5's own LoRA on 1,500 meal plans plus v5's
workout plans and chats; deploy it with `--tag test7` and test it with
`python3 test_v6_server.py test7`.

8 vCPU x 2 instances = 16 is under the default 20-vCPU-per-region Cloud Run quota; a
third instance needs more quota. A service set up with 3 needs
`gcloud run services update nexus-llm --region us-central1 --max 2` first, or
the deploy fails on the quota (`--max-instances` only sets the revision's).
A deploy right after a test can still trip it while the old revision's two
instances idle down (about 15 minutes): deploy again later.

`--min-instances 0` costs nothing while idle, but the first request after a
quiet spell also waits for the model to load. `--min-instances 1` keeps it
warm at the price of one always-on instance.

The AI coach chat wakes it as it opens (`warmNexusLlm`, a GET of `/health`,
at most once every 4 minutes per phone), so with `--min-instances 0` the
model is usually loaded by the time the player has typed their first
message. The chat itself is kept on the phone, so going back to it doesn't
ask the model anything.
