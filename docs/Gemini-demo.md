# Demonstrate a recovery

Use a fresh simulation with R02 available and S005–S007 in that rider’s custody. Existing operations, time, other open cases and reservations can change the choices. Never reset a shared database for this demo.

1. Sign in as U-SUP. Under Simulation controls report R02 unavailable. Open the new case. Inspect the decision timeline and expand earlier actions.
2. Point out who did what. Gemini chooses an investigation action and initial route objective. The backend completes mandatory checks. OR-Tools searches each eligible rider using travel, shift finish and affected-stop priority. Duplicate rider and arrival sequences are merged. Each option keeps the affected parcels together with one rider.
3. Gemini sees the verified options, prior outcomes and exclusions, then selects an option and writes a short justification. Drive includes the trip to the hub. Margin is the smallest gap between a scheduled arrival and its latest permitted arrival. Space counts unused load units. The chart compares estimates for each rider’s remaining route, not measured savings. Switch metrics and expand the other routes.
4. Approve the displayed version. Log in as the recommended rider and decline. Reopen the case as supervisor. Show the previous outcome, changed rider, metrics and new approval. The declining rider must be absent from the new options. Escalation is correct if nobody else qualifies.
5. Approve the revision. Accept as the new rider. Confirm the same parcels at the hub as both U-R02 and the receiving rider. Advance simulation time into the delivery windows only after handover. Submit proof for each parcel as the receiver. Check verification as supervisor.

The model cannot grant approval, edit custody or calculate feasibility. A single legal return is shown without a fabricated comparison. Solver estimates supply displayed numbers. Model wording remains advisory. Network failures pause the case for retry. The last 60 automated events are retained on the case alongside its audit log.

Run the isolated live test from the repository root with `LIVE_GEMINI=1 .venv/bin/python -m pytest -s -q tests/test_flow.py -k strategy_recovery`. It uses temporary SQLite and sends fictional context to Gemini. The test adapter run is labelled separately. The live run consumes API quota.
