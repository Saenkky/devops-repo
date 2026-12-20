# Runbook

Waypoint är en länkförkortare i Node.js. Den körs i **Azure App Service** och driftsätts av GitHub Actions.

| Vad                  | Värde                                                                          |
| -------------------- | ------------------------------------------------------------------------------ |
| Appens adress        | https://app-waypoint-saenkky.azurewebsites.net                                 |
| Hälsokontroll        | https://app-waypoint-saenkky.azurewebsites.net/health                          |
| Webbapp i Azure      | `app-waypoint-saenkky`                                                         |
| App Service-plan     | `asp-waypoint-saenkky` (Linux, B1)                                             |
| Resursgrupp          | `FredrikSandberg` (prenumeration DevOps-utveckling)                            |
| Pipelinens identitet | `id-waypoint-pipeline-saenkky` (OIDC, rollen Contributor bara i resursgruppen) |
| Infrastruktur        | Bicep-mallar i `infra/`                                                        |

Appen och planen tas bort när de inte används, för att de kostar. Pipelinen bygger upp dem igen ur `infra/main.bicep`.

### Innan du börjar

1.  Installera Azure CLI och GitHub CLI, och logga in:

        az login
        gh auth login

2.  Stå i repots rotmapp och kontrollera att pipelinens identitet finns:

        az identity show --name id-waypoint-pipeline-saenkky --resource-group FredrikSandberg --query name --output tsv

    Svarar den med namnet är allt klart. Saknas den, skapa den med mallen och ge GitHub det nya id:t:

        SUBJECT_PREFIX=$(gh api "repos/{owner}/{repo}/actions/oidc/customization/sub" --jq .sub_claim_prefix)
        az deployment group create --resource-group FredrikSandberg --template-file infra/identity.bicep --parameters identityName=id-waypoint-pipeline-saenkky subjectPrefix="$SUBJECT_PREFIX" --query properties.outputs.clientId.value --output tsv
        gh secret set AZURE_CLIENT_ID --body "<id:t som skrevs ut>"

3.  Kontrollera att GitHub har tre hemligheter och tre variabler:

        gh secret list
        gh variable list

    Hemligheter: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`. Variabler: `AZURE_APP_NAME`, `AZURE_APP_URL`, `AZURE_RESOURCE_GROUP`. Inga lösenord: pipelinen loggar in med OIDC.

## Deploy

En ändring går ut genom en push till `main`. Pipelinen _Infra and Deploy Pipeline_ gör resten, i den här ordningen:

1. **Infrastructure:** kör `infra/main.bicep`, som skapar planen och appen om de saknas.
2. **Build and Test:** `scripts/build.sh` och `scripts/test.sh`.
3. **Deploy:** `scripts/deploy-app-service.sh` packar commiten och laddar upp den.
4. **Smoke test:** `scripts/health-check.sh` frågar `/health` tills svaret innehåller den nya commitens id.

Steg för steg:

1.  Gör ändringen på en egen gren och öppna en pull request. Den kör bara bygget och testerna, och driftsätter inte:

        git switch -c min-andring
        git commit -am "feat: min ändring"
        git push -u origin min-andring
        gh pr create --fill
        gh pr checks

2.  Är kontrollen grön, slå ihop till `main`, och följ körningen:

        gh pr merge --merge
        gh run watch

3.  **Så ser du att det fungerade:** körningen slutar med `completed with 'success'`, och `/health` visar din commits id:

    curl https://app-waypoint-saenkky.azurewebsites.net/health
    git rev-parse origin/main

**Bygga upp allt från en tom resursgrupp**, utan någon ändring i koden:

        gh workflow run infra-deploy-pipeline.yml
        gh run watch

Ändringar som bara rör `*.md` eller `docs/` driftsätter inte (`paths-ignore`).

**Känt fel:** blir steget _Deploy to App Service_ rött med `HTTP_504` på en nyskapad app, svarade Azures driftsättningstjänst inte i tid. Kör om bara det misslyckade jobbet: `gh run rerun <id> --failed`. Se [incidentrapporten](incident-report.md).

## Roll back

Gör så här när en ny version gör appen trasig, till exempel om rökningstestet blir rött eller `/health` inte svarar 200. Först får användarna tillbaka den gamla versionen, sedan lagas koden.

1.  **Hitta den senaste gröna körningen:**

        RUN_ID=$(gh run list --workflow infra-deploy-pipeline.yml --status success --limit 1 --json databaseId --jq '.[0].databaseId')

        echo "$RUN_ID"

2.  **Kör om den.** Pipelinen driftsätter då den commiten igen, inte den trasiga:

        gh run rerun "$RUN_ID"
        gh run watch "$RUN_ID"

    Samma sak på GitHub: _Actions_ → _Infra and Deploy Pipeline_ → den senaste gröna körningen → _Re-run all jobs_.

3.  **Så ser du att den förra versionen är tillbaka:** körningen blir grön, rökningstestet kräver den gamla commitens id och får det, och `/health` svarar `"status": "healthy"`:

        curl https://app-waypoint-saenkky.azurewebsites.net/health

4.  **Laga `main`.** Den trasiga commiten ligger annars kvar och driftsätts igen vid nästa push:

        git revert --no-edit HEAD
        git push
        gh run watch

## Logs

**Pipelinens loggar** visar vilket steg som misslyckades, och varför:

- På GitHub: _Actions_ → körningen → steget med rött kryss.
- I terminalen, bara de rader som säger vad som gick fel:

      gh run view <id> --log-failed | grep -i -E "error|failed|status|==>"

**Appens loggar** visar varje anrop (`GET /health 200`) och vad appen skriver när den startar:

- I terminalen, live. Stoppa med Ctrl+C:

      az webapp log tail --name app-waypoint-saenkky --resource-group FredrikSandberg

- I portalen: öppna `app-waypoint-saenkky` → _Log stream_.

## Last tested

2026-12-19: driftsatt från en tom resursgrupp med `gh workflow run infra-deploy-pipeline.yml`. Första försöket gav `HTTP_504` (se incidentrapporten). Omkörningen med `gh run rerun --failed` blev grön, och `health-check.sh` svarade OK. [Körningen](https://github.com/Saenkky/devops-repo/actions/runs/50528986070)

## Evidence

Svensk tid. GitHub visar UTC, en timme tidigare.

**Rollback, 2026-12-16:**

| Tid   | Händelse                                                                                                                                                                      | Körning                                                                                              |
| ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| 22:18 | Senaste gröna versionen: `fix: ignore node_modules and swap files`                                                                                                            | [49907362812](https://github.com/Saenkky/devops-repo/actions/runs/49907362812)                       |
| 22:35 | Jag pushade ett fel med flit: `/health` svarar 503 när appen kör i Azure. Testerna var gröna, men rökningstestet blev rött. `/health` visade `"status": "broken on purpose"`. | [49910693213](https://github.com/Saenkky/devops-repo/actions/runs/49910693213)                       |
| 22:46 | Rollback: körde om den senaste gröna körningen med `gh run rerun`                                                                                                             | [49907362812, försök #2](https://github.com/Saenkky/devops-repo/actions/runs/49907362812/attempts/2) |
| 22:49 | Omkörningen grön. `/health` visade `"status": "healthy"` igen.                                                                                                                | samma                                                                                                |
| 22:49 | `git revert` av den trasiga commiten, pushad. Körningen grön, `main` lagad.                                                                                                   | [49913450860](https://github.com/Saenkky/devops-repo/actions/runs/49913450860)                       |

**Pipelinen misslyckas på ett fel jag lagt in med flit, 2026-12-11:** jag tog bort `.gitignore` i en pull request, och bygget blev rött ([48777349284](https://github.com/Saenkky/devops-repo/actions/runs/48777349284)). Efter revert blev det grönt ([48777816494](https://github.com/Saenkky/devops-repo/actions/runs/48777816494)).

**Miljön byggd ur Bicep, 2026-12-18:** jag tömde resursgruppen (allt utom pipelinens identitet) och körde om pipelinen. Den skapade planen och appen från noll och driftsatte koden ([50392413563, försök #2](https://github.com/Saenkky/devops-repo/actions/runs/50392413563/attempts/2)).

**Inga hemligheter, 2026-12-19:** Gitleaks v8.30.1 läste alla 14 commits: `no leaks found`. Sökning för hand med `git log --all -p | grep` efter `password=` och lösenord i adresser hittade bara platshållaren `<password>` från Waypoint. Pipelinens identitet har bara rollen Contributor, och bara på resursgruppen.
