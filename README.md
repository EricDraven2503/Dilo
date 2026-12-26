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

**Sul dispositivo** — Il tutor locale viene scelto in partenza. Su iOS 26 o successivo Dilo verifica la disponibilità di Apple Intelligence e delle lingue richieste. Per il cantonese verifica il supporto specifico di yue, così da evitare una risposta in mandarino. Per la traduzione deve essere supportata anche la lingua di arrivo. In questa modalità il tutor utilizza il modello del sistema. L’app non include i pesi di un modello.

**Server privato** — Su iOS 18 o su un dispositivo o una coppia linguistica non supportati, i dialoghi generativi, la valutazione e le traduzioni richiedono il servizio incluso. A server attivato tutte le richieste generative usano quel servizio. Il controllo delle ripetizioni e i suggerimenti predefiniti restano sull’iPhone. Il catalogo, la consultazione delle frasi e il saluto iniziale sono disponibili senza server. Il tutor simula una conversazione quotidiana e non possiede coscienza.

Il servizio è pensato per uso personale. Richiede un host con HTTPS e una chiave API OpenAI con fatturazione attiva. Le richieste possono comportare costi. Il progetto non include credenziali, un abbonamento o un server già pubblicato.

### Installazione del servizio su un host con Docker Compose

1. Prepara un dominio che punti al tuo server, con le porte 80 e 443 disponibili per Caddy. Copia sul server la cartella del progetto. Esegui i comandi dalla cartella che contiene `compose.yaml`.
2. Crea un file privato `.env` sul server. Genera un codice casuale con `openssl rand -hex 32`. Sostituisci i tre valori indicativi sotto. Il dominio va scritto senza `https://` e senza percorso.

```dotenv
APP_DOMAIN=tutor.example.org
APP_TOKEN=sostituire_con_il_codice_casuale
OPENAI_API_KEY=sostituire_con_la_chiave_del_server
OPENAI_MODEL=gpt-5.4-mini
```

3. Proteggi il file con `chmod 600 .env` e avvia `docker compose up -d --build`. Caddy gestisce HTTPS. Controlla `https://tutor.example.org/health` sostituendo il dominio. La risposta attesa è `{"ok":true}`. Questo conferma che il servizio è raggiungibile. Per verificare il modello invia poi un messaggio dall’app.
4. Su iPhone apri **Impostazioni → Tutor IA → Usa un server privato**. Inserisci l’URL base completo, per esempio `https://tutor.example.org`, e il solo valore di `APP_TOKEN`. Conferma con il segno di spunta. Il codice è conservato nel Portachiavi. La chiave OpenAI deve restare sul server.
5. Per tornare al modello locale disattiva il server e conferma. Questo rimuove il codice dal Portachiavi. Per fermare il servizio usa `docker compose down` sul server.

In alternativa, dietro un reverse proxy HTTPS già disponibile, esporta le variabili `APP_TOKEN` e `OPENAI_API_KEY` e avvia `node Server/server.mjs` con Node.js 22 o successivo. L’indirizzo di ascolto predefinito è `127.0.0.1:8787`. Il client aggiunge `/v1/turn` all’URL base.

## Uso e progressi

- La prima apertura usa l’inglese, la voce e il dialogo libero. L’interfaccia e la lingua delle traduzioni sono impostate sull’italiano. La traduzione si attiva col pulsante a sinistra.
- Tocca il microfono per iniziare. Toccalo di nuovo per concludere oppure fai una pausa di circa due secondi. Ogni registrazione dura al massimo 45 secondi. L’icona dell’altoparlante ripete o interrompe la risposta del tutor.
- L’onda mostra i picchi positivi e negativi dell’audio effettivo, dal microfono o dal mixer che riproduce la voce del tutor. Tocca il tracciato per riascoltare o fermare la voce e per terminare l’ascolto del microfono. Allarga o stringi due dita per regolare l’altezza visiva senza modificare il volume. Il grafico conserva in memoria circa un secondo di picchi. In assenza di segnale la linea è piatta.
- Il pulsante piccolo sopra il microfono passa alla chat. La nuvoletta grande segnala la modalità. In chat scrivi nel campo e invia con la freccia. Il testo tradotto appare in grigio sotto la risposta. In modalità vocale senti l’originale e, se attiva, leggi la traduzione.
- Le frasi in russo, mandarino, cantonese e giapponese mostrano sotto l’originale una lettura in caratteri latini dello stesso colore bianco. Le letture restano visibili anche con la traduzione attiva. Il riconoscimento parziale, la chat e le frasi salvate usano la stessa funzione di lettura. Il salvataggio conserva sempre la frase originale.
- Il dizionario mantiene intestazione, schede e posizione di scorrimento al cambio tra corso e frasi salvate.
- Il segnalibro memorizza l’ultima frase del tuo messaggio o della trascrizione, mantenendo punteggiatura e maiuscole. Una frase viene salvata una sola volta per intervento. Il dizionario ABC apre il corso e le frasi della lingua attiva.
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

**Se usi il server privato**, aggiorna anche `Server/server.mjs` e `Dilo/Resources/Catalog.json` sull’host. Con Docker Compose esegui `docker compose up -d --build tutor` nella cartella del progetto. Il push per la compilazione iOS non distribuisce il server. Il tutor su iPhone richiede soltanto la nuova app.

## Letture e pronuncia

L’app genera localmente la traslitterazione del cirillico, il Pinyin con i segni di tono, il Jyutping con i numeri dei toni e il rōmaji con la segmentazione giapponese di Apple. Le letture automatiche possono essere imprecise per nomi propri, omografi, parole rare e testi parziali. Le letture non vengono aggiunte al testo inviato al tutor.

Per il cantonese il progetto include un adattamento dei dati aperti di [rime-cantonese di CanCLID](https://github.com/rime/rime-cantonese/tree/2376ee9cb7b0126b73a9ed07996e948e91e831f4). Vedi [attribuzione e licenza CC BY 4.0](Dilo/Resources/Jyutping-LICENSE.txt).

## Dati e limiti

Il riconoscimento vocale usa Speech e privilegia il dispositivo. Se necessario il sistema può inviare audio ad Apple per il riconoscimento. La disponibilità di dettatura e voci dipende dalla configurazione di iOS, dalla lingua e dalla rete. Se una voce manca, usa la chat o installa la voce nelle impostazioni di accessibilità di iPhone.

Il server del tutor riceve al massimo gli ultimi 16 messaggi di testo, l’identificativo dello scenario, il livello e le lingue. Riceve anche i numeri delle abilità già dimostrate, l’ultimo obiettivo proposto e un contatore di scambi senza nuovi progressi. Se attivi la traduzione su un dialogo già avviato, le risposte precedenti da tradurre possono essere inviate singolarmente. Il servizio inoltra il testo a OpenAI con `store: false`. Il codice del servizio non archivia i dialoghi. Restano applicabili le condizioni di trattamento del fornitore e dell’host. Evita dati personali reali negli esercizi.

**Svuota la cache** cancella le traduzioni e le letture temporanee e la cache URL dell’app. Non tocca progressi, frasi, credenziali, voci e modelli di sistema. I dialoghi vengono tenuti in memoria fino a 80 messaggi ciascuno. Prima di una distribuzione pubblica servono autenticazione per utente, controlli di spesa, una verifica delle informative privacy e il collaudo sui dispositivi di destinazione.

## Verifiche

Su Mac, dalla cartella del progetto, esegui `sh Tests/check.sh` con Xcode e Node.js 22 o successivo. Lo script controlla la sintassi, compila la logica, verifica 500 combinazioni di lingua e lezione, simula 1.500 recuperi mirati, controlla gli scambi prolungati, esegue i test HTTP con risposte simulate e avvia la compilazione per simulatore quando trova Xcode. Per i soli test del servizio usa `node --test Tests/ServiceTests.mjs`.

Prima di distribuire prova su un iPhone con iOS 18 e su uno con l’ultima versione. Verifica un rifiuto dei permessi, un’interruzione audio, l’avviso di livello, la chiusura di una lezione, il cambio lingua durante una risposta, il riavvio dopo il salvataggio, l’assenza di rete e la lettura con VoiceOver. Confronta in particolare pronuncia e lessico di mandarino e cantonese.

## Riferimenti tecnici

- [SDK e versioni supportate da Xcode](https://developer.apple.com/xcode/system-requirements)
- [Lingue supportate da Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models)
- [Riconoscimento vocale sul dispositivo](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition)
- [Risposte strutturate di OpenAI](https://developers.openai.com/api/docs/guides/structured-outputs) e [modello configurato](https://developers.openai.com/api/docs/models/gpt-5.4-mini)
