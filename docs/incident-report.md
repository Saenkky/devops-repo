# Incident report

**Datum:** 2026-12-19

**Kort:** Driftsättningen till en nyskapad App Service misslyckades med HTTP 504. En omkörning löste det.

## Timeline

Svensk tid (loggen på GitHub visar UTC, en timme tidigare).

- 20:19 Jag startade _Infra and Deploy Pipeline_ för hand (`gh workflow run`). Resursgruppen var tom, så Bicep skulle skapa planen och appen från noll.
- 20:21 Jobbet _Infrastructure_ blev grönt: planen och appen skapades.
- 20:21 _Build and Test_ blev grönt.
- 20:21 _Deploy to App Service_ började ladda upp koden.
- 20:25 Upptäckt: pipelinen blev röd i `gh run watch`. Steget _Deploy to App Service_ gav `HTTP_504`. Rökningstestet kördes aldrig. Ingen användare påverkades: appen var nyskapad och hade inte svarat på något än.
- 20:27 Jag läste loggen med `gh run view <id> --log-failed` och hittade felraden.
- 20:28 Jag körde om bara det misslyckade jobbet med `gh run rerun <id> --failed`.
- 20:32 Mildrat: omkörningen blev grön, och rökningstestet fick den nya versionen att svara på `/health`.

[Körningen på GitHub](https://github.com/Saenkky/devops-repo/actions/runs/50528986070)

## Cause

**Vad som utlöste felet:** appen var helt ny. Bicep skapade den, och direkt efteråt försökte pipelinen driftsätta koden. Kudu, Azures tjänst som tar emot zip-filen och kör `npm install`, startade på en kall maskin och svarade inte i tid.

**Vad i systemet släppte igenom det:** deploy-skriptet (`scripts/deploy-app-service.sh`) försöker bara en gång. Pipelinen väntar inte på att en nyskapad app är redo innan den driftsätter.

**Loggraden som visade det:**

    ERROR: Deployment failed.
    Error Code  : HTTP_504
    Kudu Status : 504
    Raw Error   : 504.0 GatewayTimeout

Felet låg inte i koden: testerna var gröna, och samma commit gick igenom vid omkörningen fyra minuter senare. Det bekräftar att det var den kalla starten.

## What I am doing about it

- **Runbooken får en rad om felet:** blir _Deploy to App Service_ rött med `HTTP_504` på en nyskapad app, kör om det misslyckade jobbet med `gh run rerun <id> --failed`. **Klart:** 2026-12-20, se [runbooken](runbook.md).
- **Deploy-skriptet kan försöka igen själv** vid 504, några gånger med en paus emellan, på samma sätt som `health-check.sh` redan gör. **Inte gjort:** det är en möjlig förbättring efter kursen.

## AI support

**Vad jag frågade:** varför steget _Deploy to App Service_ blev rött, och hur jag hittar felet i loggen.

**Vad som hjälpte:**

- AI:n ställde upp rapporten under mallens rubriker utifrån mina anteckningar och tider. Jag har läst varje rad och kontrollerat tider och loggrader mot GitHub.
- AI:n påminde mig om att läsa loggen innan jag ändrade något.
- Kommandot `gh run view <id> --log-failed | grep -i -E "error|failed|status|==>"` plockade fram felraden.
- AI:n kände igen 504 och Kudu som ett känt problem med nya appar, som också nämns i modul 06.

**Vad den hade fel om:**

- Det första kommandot den föreslog, `gh run view <id> --log-failed | tail -30`, visade bara de sista raderna, där Git städar efter jobbet. Felet stod längre upp, så det kommandot hittade det inte.
- AI:n gissade på orsaken (kall start) innan den var bevisad. Jag kontrollerade gissningen själv genom att köra om jobbet utan att ändra något. När det gick igenom var gissningen bekräftad.
