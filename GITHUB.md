# Compilare Dilo da GitHub

Il progetto si compila su un runner macOS di GitHub Actions. Puoi avviare la compilazione da Windows. Per la prima build bastano il repository e GitHub Actions abilitato. Le credenziali Apple servono solo per l’IPA firmata.

## 1. Caricare il progetto

**Con GitHub Desktop sul PC di sviluppo** scegli **File → Add local repository** e indica la cartella locale `Dilo` che contiene `.git`. Premi **Publish repository**, scegli il nome e mantieni selezionata la visibilità privata, se desiderata.

**Partendo dallo ZIP** estrai tutto. Crea su GitHub un repository vuoto senza README iniziale. Apri PowerShell nella cartella estratta, al livello in cui si trovano `Dilo.xcodeproj` e `.github`. Sostituisci `NOMEUTENTE` con il tuo account e `Dilo` con il nome del repository.

```powershell
git init -b main
git add .
git commit -m "Dilo per iPhone"
git remote add origin https://github.com/NOMEUTENTE/Dilo.git
git push -u origin main
```

Controlla nella scheda **Code** che compaiano direttamente `.github/workflows/ios.yml`, `.github/workflows/adhoc.yml`, `Dilo.xcodeproj`, `Dilo`, `Scripts` e `Tests`. Se carichi solo lo ZIP o metti tutto in una sottocartella, GitHub non rileverà i workflow.

## 2. Compilazione automatica senza firma

Ogni push a `main` o `master` e ogni pull request avvia **Dilo iOS**. Puoi anche scegliere **Actions → Dilo iOS → Run workflow**. Il runner `macos-26-intel` usa l’Xcode stabile più recente installato nell’immagine e mostra le versioni nel log. La versione minima dell’app è iOS 18.0. Il flusso esegue i test Swift e Python e compila in Release per simulatore e iPhone arm64. Per iPhone risolve le dipendenze Swift Package Manager (MLX Swift LM 2.31.3 e MLX Swift 0.31.3) e installa Metal Toolchain se manca. La prima compilazione può richiedere più tempo.

Apri l’esecuzione terminata e scorri fino ad **Artifacts**. Estrai l’archivio esterno scaricato da GitHub.

| Artefatto | Utilizzo |
| --- | --- |
| **Dilo-Simulator** | Contiene `Dilo-Simulator.zip`. Estrailo per ottenere `Dilo.app` per il simulatore iOS su Mac. |
| **Dilo-iPhone-unsigned** | Contiene `Dilo-unsigned.ipa` per iPhone. Va firmata prima dell’installazione. |

Gli artefatti restano disponibili per 14 giorni entro i limiti del repository. Il simulatore usa una copia temporanea del progetto senza MLX, anche sui Mac Intel. Per iPhone si compila il progetto originale e si verifica la presenza della libreria Metal nell’app. Entrambe le IPA mantengono i pesi del modello fuori dal pacchetto. Il download opzionale si avvia su iPhone da **Impostazioni → Tutor IA**. Per il collaudo di Qwen, della voce e del microfono usa un dispositivo fisico.

## 3. IPA firmata per il tuo iPhone

**Dilo IPA firmata** è un workflow manuale separato per la distribuzione Ad Hoc. Richiede un account Apple Developer abilitato alla distribuzione, un certificato **Apple Distribution** con chiave privata e un profilo **Ad Hoc** valido che includa il dispositivo su cui vuoi installare Dilo. Usa un identificatore app esplicito. Il workflow ricava identificatore, Team e UUID dal profilo.

1. Sul portale Apple registra il tuo iPhone tramite UDID e crea l’App ID. Crea il profilo Ad Hoc per quell’App ID, il certificato di distribuzione e il dispositivo. Scarica il file `.mobileprovision`.
2. Procurati il certificato con chiave privata esportato come `.p12` con password. Se il certificato è su un Mac, puoi esportarlo da **Accesso Portachiavi → I miei certificati**. Un file `.cer` da solo non contiene la chiave privata richiesta.
3. Nel repository apri **Settings → Environments → New environment**. Chiamalo `ios-signing`. Consenti la distribuzione solo dal ramo predefinito e abilita l’approvazione prima della firma se disponibile. I segreti si possono anche configurare in **Settings → Secrets and variables → Actions**.
4. Inserisci i tre segreti indicati sotto. Copia i file uno alla volta da PowerShell sul tuo PC. Se necessario adegua i percorsi.

| Nome del segreto | Valore |
| --- | --- |
| `BUILD_CERTIFICATE_BASE64` | Contenuto Base64 del file P12 |
| `P12_PASSWORD` | Password di esportazione del P12 |
| `BUILD_PROVISION_PROFILE_BASE64` | Contenuto Base64 del profilo Ad Hoc |

Per copiare il primo valore negli appunti, esegui il comando e incollalo subito nel segreto corrispondente.

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path '.\Dilo.p12').Path)) | Set-Clipboard
```

Ripeti per il profilo.

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path '.\Dilo.mobileprovision').Path)) | Set-Clipboard
```

Tieni i file originali e la password fuori dal repository. Anche il testo Base64 è riservato. GitHub riceve le credenziali attraverso i segreti. Il workflow le usa solo nel passaggio di firma sul ramo predefinito, verifica la firma dell’app esportata e carica esclusivamente l’IPA come artefatto.

5. Apri **Actions → Dilo IPA firmata → Run workflow** sul ramo predefinito. Al termine, in **Artifacts**, scarica **Dilo-iPhone-AdHoc** ed estrai `Dilo-AdHoc.ipa`. La firma è valida per gli iPhone inclusi nel profilo. Puoi installare il pacchetto con gli strumenti di distribuzione Ad Hoc di Apple. Non viene effettuato alcun invio automatico all’App Store o a TestFlight.

## Se qualcosa non va

- **La scheda Actions è vuota** — Verifica che i due file YAML siano nel percorso esatto `.github/workflows` sul ramo predefinito. Controlla **Settings → Actions → General** e la disponibilità dei minuti macOS nel piano GitHub.
- **Il flusso di firma è saltato** — Eseguilo dal ramo predefinito. Se richiesto, autorizza l’ambiente `ios-signing`.
- **Firma rifiutata** — Controlla che certificato, chiave privata e profilo appartengano allo stesso Team, che il profilo sia Ad Hoc e che non sia scaduto.
- **Apple Intelligence non disponibile** — Su iPhone scegli [Qwen 3 nel pannello del tutor](README.md#come-attivare-il-tutor). Il modello si scarica dal telefono e non serve alcun segreto GitHub per il tutor.

## Riferimenti

- [Runner macOS disponibili su GitHub](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) e [versioni di Xcode nell’immagine macOS 26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md)
- [Certificati Apple nei runner di GitHub Actions](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)
- [Profilo di provisioning Ad Hoc di Apple](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/)
- [Download degli artefatti GitHub](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)
