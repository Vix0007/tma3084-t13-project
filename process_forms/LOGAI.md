# LOGAI – Log of AI use

Maintained by the Support Manager. Add a row whenever an AI tool is used for project work.

| No | Date | Member | AI tool | Used for | Our own work / how it was checked |
|---|---|---|---|---|---|
| 1 | 18/11/2026 | Romeo | Gemini | Suggesting how to split the project work into tasks | Final task allocation agreed by the team (Proposal, Table 9) |
| 2 | 19/11/2026 | Izzat | Claude | Help with layout ideas while designing the UI | All screens designed by Izzat in Figma |
| 3 | 19/11/2026 | Izzan | Claude | Boilerplate Flutter code when converting the Figma screens | Screens built by Izzan; compared against the Figma design |
| 4 | 19/11/2026 | Vickson | Claude | Git and GitHub setup (repository structure, CI workflow, README) and fixing small UI differences from the Figma design | Reviewed by Vickson; `flutter analyze` and `flutter test` pass |
| 5 | 17–20/12/2026 | Vickson | Claude (Opus) | Drafting Vickson's SDS and STD sections and figures; three AI reviewers checked them against the SRS, the template and the technical design | Content decided and reviewed by Vickson; review findings fixed before submission |
| 6 | 20/12/2026 | Vickson | Claude (Opus) | Backend for FR-20, FR-30, FR-AI-01 and Auth: Supabase migrations, RLS, SQL functions, Edge Functions (ai-proxy, notify, cleanup), Flutter repositories/providers/services and screen wiring, and the 15 planned tests (branch `feat/vickson-backend-ai-finance`) | 74/74 pgTAP assertions, 10/10 ai-proxy unit tests, 50/50 Flutter tests and `flutter analyze` pass; independent AI code review; second-member review needed on the PR before merge |
| 7 | 20–21/12/2026 | Vickson | Claude (Opus) | Live testing on the dev project and fixes found by it: AI prompt v3/v4 (southwest Sarawak, places per area and trip type, made-up places dropped), `trip_types` column and 41 tagged destinations, ai-proxy speed changes, Android INTERNET permission, editable trip details in the AI sheet; scripts for the live tests | TC-AI-03 run 2 20/20 under 5 s; TC-AI-06 B/C pass; TC-AI-11 retest 77/79 relevant, rated by Vickson and Izzat; 74/74 pgTAP, 12/12 ai-proxy, 50/50 Flutter tests pass; CI 4/4 green |
