# Dilo per iPhone

Dilo è un’app SwiftUI per esercitarsi nelle conversazioni quotidiane in inglese, russo, cinese mandarino, cinese cantonese e giapponese. Il progetto usa l’SDK iOS installato in Xcode e ha come versione minima iOS 18.0.

## Compilare con GitHub Actions

Segui [la guida per GitHub](GITHUB.md). Il workflow **Dilo iOS** verifica il progetto e produce l’app per simulatore e un’IPA da firmare. Il workflow manuale **Dilo IPA firmata** genera un’IPA Ad Hoc per i dispositivi registrati nel profilo Apple.

## Avvio locale con Xcode

1. Su un Mac con Xcode aggiornato apri **Dilo.xcodeproj**. Il progetto non richiede pacchetti Swift esterni. Per il tutor locale serve un SDK che includa Foundation Models, disponibile da Xcode 26.
2. Seleziona il target **Dilo**. In **Signing & Capabilities** seleziona il tuo Team e assegna un identificatore univoco, ad esempio `it.tuonome.dilo`.
3. Seleziona il tuo iPhone come destinazione e premi **⌘R**. Al primo uso del microfono autorizza sia la registrazione sia il riconoscimento vocale. Per le prove audio usa un iPhone fisico.
4. In **Impostazioni → Tutor IA** controlla lo stato. Se vedi **Su iPhone**, puoi iniziare direttamente. Se vedi **Configura**, segui la sezione successiva.

L’anteprima HTML fornita separatamente usa il microfono del browser su autorizzazione e mostra l’onda dal vivo. I dialoghi sono esempi. Per provare il passaggio al verde usa la chat nella prima lezione. Il tracciato dei saluti e delle risposte inglesi è ricavato da audio sintetizzato. Per le altre voci la sintesi del browser può riprodurre l’audio senza esporre i campioni. La dettatura, le conversazioni generative e la valutazione completa sono funzioni dell’app iPhone.

## Come attivare il tutor

### Quale tutor può funzionare sul tuo iPhone

| Versione | Tutor su iPhone | ChatGPT sul computer personale |
| --- | --- | --- |
| iOS 18.x | Apple non mette a disposizione delle app il modello Foundation Models. Restano disponibili il corso, le frasi e le parti predefinite. | Sì, con il server configurato. |
| iOS 26.x | Richiede un iPhone compatibile con Apple Intelligence, funzione attiva, modello scaricato e lingue supportate. | Sì, anche quando manca una lingua sul dispositivo. |
| iOS 27 | Dilo controlla il modello disponibile in quel momento e le lingue che accetta. | Sì, con lo stesso abbinamento. |

**Impostazioni → Tutor IA → Su iPhone** indica il motivo per cui il tutor locale è disponibile o meno. Apple Intelligence richiede un dispositivo compatibile, tra cui iPhone 15 Pro, 15 Pro Max e modelli successivi compatibili, oltre a lingua, regione e spazio sufficienti. Dopo un aggiornamento il modello può essere ancora in preparazione. Riapri il pannello per aggiornare lo stato. Vedi i [requisiti Apple](https://support.apple.com/it-it/121115) e il [controllo di disponibilità del modello](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models).

Dilo chiede al sistema se supporta la lingua di studio. Per il cantonese richiede esplicitamente `yue`. Se la traduzione automatica è attiva serve anche la lingua di destinazione. Prova a disattivarla per isolare il problema. Le richieste «Come si dice…?» richiedono invece la lingua di studio e quella dell’app. Dettatura e voci di sintesi dipendono da servizi iOS separati.

**ChatGPT in Siri** è una funzione di sistema, introdotta con [iOS 18.2](https://support.apple.com/it-it/121161) e soggetta ai requisiti locali di Apple. Su iOS 27 si configura in [Impostazioni → Siri → ChatGPT](https://support.apple.com/it-it/guide/iphone/iph00fd3c8c2/ios). Dilo verifica la versione di iOS e mostra la guida. Apple non documenta un’interfaccia pubblica per leggere lo stato di quell’accesso o riutilizzarlo direttamente nell’app. Il server personale funziona indipendentemente da Siri.

### Collegare ChatGPT da Windows

Il servizio è per uso personale. Richiede un [piano ChatGPT Plus o Pro idoneo e il consenso a usare il piano](https://developers.openai.com/siwc/quickstart). I messaggi consumano la quota del piano o il saldo crediti applicabile. Se l’accesso viene negato o la quota termina, Dilo si ferma. Non è prevista una chiave API né un passaggio automatico a un servizio a consumo.

1. Installa [Node.js 22 o successivo](https://nodejs.org/) sul PC. Dalla cartella del progetto fai doppio clic su **Avvia-Dilo.cmd**. Alla prima esecuzione installa la libreria di verifica. Lascia aperta la finestra e mantieni il computer acceso e raggiungibile.
2. Sullo **stesso computer** apri [il pannello Dilo](http://127.0.0.1:8788/). Clicca **Continue with ChatGPT**, accedi sul sito OpenAI e autorizza l’uso del piano. Se hai già collegato un account, selezionalo dall’elenco. Dilo sceglie un modello disponibile sul tuo account, preferendo una versione mini. Nel pannello puoi cambiarlo.
3. Installa [Tailscale](https://tailscale.com/download) sul computer e sull’iPhone e collegali alla stessa rete privata. In PowerShell esegui `tailscale serve --bg 8787`. Segui l’eventuale collegamento per abilitare HTTPS. Conserva l’indirizzo HTTPS restituito, per esempio `https://nome-pc.rete.ts.net`. Usa [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) e tieni privata la porta **8788** del pannello di accesso. Se disponi già di un proxy HTTPS privato, puoi inoltrarlo a `127.0.0.1:8787` e saltare Tailscale.
4. In Safari su iPhone apri l’indirizzo HTTPS seguito da `/health`. La risposta `{"ok":true}` verifica la connessione al PC. Serve una vera risposta del tutor per controllare anche il piano. Per l’app usa l’URL base, senza `/health` o `/v1/turn`.
5. Sul PC seleziona **Mostra codice Dilo**. Nell’app apri **Impostazioni → Tutor IA**, attiva **Usa un server privato · ChatGPT** e inserisci l’URL HTTPS e l’intero codice che inizia con `Dilo-`. Conferma con la spunta. Per il collaudo invia una domanda in dialogo libero. Il saluto iniziale è precaricato.

Il codice autorizza il consumo della tua quota e va tenuto privato. È salvato nel Portachiavi dell’iPhone. Le credenziali OpenAI restano sul computer. Su Windows l’archivio `%LOCALAPPDATA%\Dilo\account.dat` è protetto con DPAPI per l’utente corrente. Su macOS e Linux il file `~/.dilo/account.dat` è accessibile solo al proprietario. Ogni account ha un suo codice. **Disconnetti** nel pannello tenta la revoca, elimina le credenziali locali e invalida il codice. In caso di revoca non confermata scollega Dilo anche nelle impostazioni di ChatGPT. Puoi controllare [l’utilizzo del piano](https://chatgpt.com/settings/usage).

Disattivando il server nell’app e confermando, Dilo rimuove il codice dal Portachiavi e torna al tutor locale. Per fermare il processo sul PC premi Ctrl+C. Se vuoi disattivare anche l’inoltro usa `tailscale serve --https=443 off` per la configurazione predefinita. L’accesso sul computer si conserva per il prossimo avvio.

### Avvio manuale e Docker

Dalla cartella principale con Node.js 22 o successivo esegui i seguenti comandi. In PowerShell puoi scrivere `npm.cmd` al posto di `npm`.

```sh
npm --prefix Server ci --ignore-scripts
node Server/server.mjs
```

Per chi ha già un dominio HTTPS e usa Docker Compose, imposta solo `APP_DOMAIN` nel file locale `.env`, poi esegui `docker compose up -d --build`. Caddy inoltra al tutor sulla porta interna 8787. Il pannello viene pubblicato solo su `127.0.0.1:8788` del computer con Docker. Esegui l’accesso da quel computer. Il volume privato `account` conserva la sessione. Proteggi il computer, i volumi e gli eventuali backup. Non condividere o pubblicare il pannello. Se aggiorni da una versione precedente, rimuovi le vecchie credenziali dal file locale, ricostruisci il servizio e abbina nuovamente l’iPhone con il codice Dilo.

## Uso e progressi

- La prima apertura usa l’inglese, la voce e il dialogo libero. L’interfaccia e la lingua delle traduzioni sono impostate sull’italiano. La traduzione si attiva col pulsante a sinistra.
- Tocca il microfono per iniziare. Toccalo di nuovo per concludere oppure fai una pausa di circa due secondi. Ogni registrazione dura al massimo 45 secondi. L’icona dell’altoparlante ripete o interrompe la risposta del tutor.
- Per chiedere aiuto in italiano mentre studi inglese, tieni premuto il microfono per mezzo secondo e dì «Dimmi come si dice vorrei un tavolo per due». Il tocco breve usa la lingua di studio. In chat digita direttamente la richiesta. Il tutor spiega nella lingua dell’app e propone un esempio nella lingua di studio. L’aiuto non conta per la valutazione, non modifica gli obiettivi e non viene inviato nella cronologia successiva. La traduzione automatica mantiene la propria impostazione.
- L’onda mostra i picchi positivi e negativi dell’audio effettivo, dal microfono o dal mixer che riproduce la voce del tutor. Tocca il tracciato per riascoltare o fermare la voce e per terminare l’ascolto del microfono. Allarga o stringi due dita per regolare l’altezza visiva senza modificare il volume. Il grafico conserva in memoria circa un secondo di picchi. In assenza di segnale la linea è piatta.
- Il pulsante piccolo sopra il microfono passa alla chat. La nuvoletta grande segnala la modalità. In chat scrivi nel campo e invia con la freccia. Il testo tradotto appare in grigio sotto la risposta. In modalità vocale senti l’originale e, se attiva, leggi la traduzione.
- Le frasi in russo, mandarino, cantonese e giapponese mostrano sotto l’originale una lettura in caratteri latini dello stesso colore bianco. Le letture restano visibili anche con la traduzione attiva. Il riconoscimento parziale, la chat e le frasi salvate usano la stessa funzione di lettura. Il salvataggio conserva sempre la frase originale.
- Il dizionario mantiene intestazione, schede e posizione di scorrimento al cambio tra corso e frasi salvate.
- Il segnalibro memorizza l’ultima frase del tuo messaggio o della trascrizione, mantenendo punteggiatura e maiuscole. Una frase viene salvata una sola volta per intervento. Il dizionario ABC apre il corso e le frasi della lingua attiva. In **Frasi salvate** scorri da destra a sinistra e tocca **Elimina**. Uno scorrimento completo elimina subito la sola voce selezionata.
- Il corso comprende 20 conversazioni per livello. Ogni livello accetta le lezioni in ordine libero. Il passaggio al livello seguente avviene dopo aver completato tutte le 20 lezioni del precedente. Le lezioni anticipate rimangono verdi. Dopo la centesima il livello massimo resta C1.
- Per superare una lezione devi dimostrare le tre abilità della scena, anche in ordine diverso o in una sola risposta. Il tutor valuta inoltre la lingua e l’autonomia. Il conteggio dei messaggi da solo non assegna il superamento. La valutazione è indicativa e non conferisce certificazioni.
- Il cambio di lingua conserva i dialoghi nella sessione. Impostazioni, risultati e frasi salvate persistono anche dopo la chiusura. Il dialogo libero e quello di studio restano separati. Scegliere una nuova lezione riavvia la pratica guidata.

## Come si svolge una lezione

I 100 scenari sono condivisi tra le lingue. Ogni voce di `Dilo/Resources/Catalog.json` specifica il ruolo, una situazione concreta e tre abilità osservabili. La lezione ricorda quelle già dimostrate anche quando i primi messaggi non rientrano più nel contesto inviato al tutor. I progressi nella singola conversazione sono temporanei. I completamenti restano salvati come prima.

| Livello | Minimo di risposte distinte | Come si sviluppa lo scambio |
| --- | ---: | --- |
| A1 | 1 | Una richiesta alla volta, parole comuni e frasi brevi. |
| A2 | 2 | Una scelta, un motivo o un breve racconto collegato. |
| B1 | 3 | Un imprevisto a cui reagire con una spiegazione. |
| B2 | 4 | Un’obiezione da discutere, con priorità e compromessi. |
| C1 | 5 | Una sfumatura implicita, un cambio di prospettiva o di registro. |

Le soglie sono minimi. Il tutor può proseguire finché manca un’abilità o serve altra pratica. In caso di domanda ripetuta, la stessa logica in voce e in chat sceglie un aiuto per ciò che manca. Ripetere tre volte la stessa risposta porta a un suggerimento di riformulazione al quarto invio identico. Il dialogo libero resta senza valutazione.

Per collaudare **Presentarsi** in inglese, rispondi “My name is Luca.” Il tutor dovrebbe lasciarti chiedere il suo nome. Se ripeti la risposta, prova a seguire il suggerimento “And you?”. Dopo la risposta del compagno puoi dire “Nice to meet you!”. Per una prova più lunga, apri **Un treno cancellato** e confronta due percorsi prima di spiegare il tuo orario e proporre un’alternativa. Cambia fra voce e chat durante la prova e controlla che le risposte precedenti restino nella stessa conversazione.

**Se usi il server privato**, aggiorna la cartella del progetto anche sul computer del tutor e riavvia il servizio. Il push per la compilazione iOS non distribuisce il server. Per l’uso locale basta aggiornare l’app.

## Letture e pronuncia

L’app genera localmente la traslitterazione del cirillico, il Pinyin con i segni di tono, il Jyutping con i numeri dei toni e il rōmaji con la segmentazione giapponese di Apple. Le letture automatiche possono essere imprecise per nomi propri, omografi, parole rare e testi parziali. Le letture non vengono aggiunte al testo inviato al tutor.

Per il cantonese il progetto include un adattamento dei dati aperti di [rime-cantonese di CanCLID](https://github.com/rime/rime-cantonese/tree/2376ee9cb7b0126b73a9ed07996e948e91e831f4). Vedi [attribuzione e licenza CC BY 4.0](Dilo/Resources/Jyutping-LICENSE.txt).

## Dati e limiti

Il riconoscimento vocale usa Speech e privilegia il dispositivo. Se necessario il sistema può inviare audio ad Apple per il riconoscimento. La disponibilità di dettatura e voci dipende dalla configurazione di iOS, dalla lingua e dalla rete. Se una voce manca, usa la chat o installa la voce nelle impostazioni di accessibilità di iPhone.

Il server del tutor riceve al massimo gli ultimi 16 messaggi di testo, l’identificativo dello scenario, il livello e le lingue. Riceve anche i numeri delle abilità già dimostrate, l’ultimo obiettivo proposto e un contatore di scambi senza nuovi progressi. Se attivi la traduzione su un dialogo già avviato, le risposte precedenti da tradurre possono essere inviate singolarmente. Il servizio inoltra il testo a OpenAI con `store: false`. Il codice del servizio non archivia i dialoghi. Restano applicabili le condizioni di trattamento del fornitore e dell’host. Evita dati personali reali negli esercizi.

**Svuota la cache** cancella le traduzioni e le letture temporanee e la cache URL dell’app. Non tocca progressi, frasi, credenziali, voci e modelli di sistema. I dialoghi vengono tenuti in memoria fino a 80 messaggi ciascuno. Prima di una distribuzione pubblica servono autenticazione per utente, controlli di spesa, una verifica delle informative privacy e il collaudo sui dispositivi di destinazione.

## Verifiche

Su Mac, dalla cartella del progetto, esegui `npm --prefix Server ci --ignore-scripts` e poi `sh Tests/check.sh` con Xcode e Node.js 22 o successivo. Lo script controlla la sintassi, compila la logica, verifica 500 combinazioni di lingua e lezione, simula 1.500 recuperi mirati, controlla gli scambi prolungati, esegue i test HTTP con risposte simulate e verifica il riconoscimento delle richieste di aiuto nelle 22 lingue, la persistenza dopo l’eliminazione, l’accesso OAuth simulato e i limiti del piano. Avvia la compilazione per simulatore quando trova Xcode. Per i soli test del servizio usa `node --test Tests/ServiceTests.mjs`.

Prima di distribuire prova su un iPhone con iOS 18 e su uno con l’ultima versione. Verifica un rifiuto dei permessi, un’interruzione audio, l’avviso di livello, la chiusura di una lezione, il cambio lingua durante una risposta, il riavvio dopo il salvataggio, l’assenza di rete e la lettura con VoiceOver. Confronta in particolare pronuncia e lessico di mandarino e cantonese.

## Riferimenti tecnici

- [SDK e versioni supportate da Xcode](https://developer.apple.com/xcode/system-requirements)
- [Lingue supportate da Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models)
- [Riconoscimento vocale sul dispositivo](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition)
- [Accesso ufficiale con ChatGPT su un computer personale](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)
- [Gestione degli account e delle sessioni](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions)
- [Modelli e risposte in streaming con il piano ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference)
