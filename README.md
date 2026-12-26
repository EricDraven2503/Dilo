# Dilo per iPhone

Dilo è un’app SwiftUI per esercitarsi nelle conversazioni quotidiane in inglese, russo, cinese mandarino, cinese cantonese e giapponese. Il progetto usa l’SDK iOS installato in Xcode e ha come versione minima iOS 18.0.

## Compilare con GitHub Actions

Segui [la guida per GitHub](GITHUB.md). Il workflow **Dilo iOS** verifica il progetto e produce l’app per simulatore e un’IPA da firmare. Il workflow manuale **Dilo IPA firmata** genera un’IPA Ad Hoc per i dispositivi registrati nel profilo Apple.

## Avvio locale con Xcode

1. Su un Mac con Xcode 26 o successivo apri **Dilo.xcodeproj**, lascia risolvere i pacchetti Swift e installa [Metal Toolchain](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) se richiesto.
2. Seleziona il target **Dilo**. In **Signing & Capabilities** seleziona il tuo Team e assegna un identificatore univoco, ad esempio `it.tuonome.dilo`.
3. Seleziona il tuo iPhone come destinazione e premi **⌘R**. Al primo uso del microfono autorizza sia la registrazione sia il riconoscimento vocale. Per le prove audio usa un iPhone fisico.
4. Apri **Impostazioni → Tutor IA** e seleziona il tutor.

## Come attivare il tutor

**Apple Intelligence** è il tutor predefinito. Da iOS 26 Dilo verifica la disponibilità di Foundation Models e delle lingue richieste. Il pannello indica se il modello è in preparazione, se la funzione è spenta o se una delle lingue non è disponibile. Vedi i [requisiti Apple](https://support.apple.com/it-it/121115).

**Qwen 3 · 1.7B · 4 bit** è il secondo tutor, disponibile anche su iOS 18. Funziona all’interno di Dilo su un iPhone con Metal e memoria sufficiente. Puoi usarlo indipendentemente da Apple Intelligence. Non servono un computer, un’altra app, credenziali o chiavi API.

1. In **Impostazioni → Tutor IA** tocca **Qwen 3** e conferma **Scarica**. Per il primo download da Hugging Face sono necessari circa 984 MB, più spazio temporaneo. È consigliato il Wi-Fi.
2. Lascia Dilo in primo piano. **Pausa** conserva i blocchi ricevuti. Se passi a un’altra app o chiudi Dilo, torna nello stesso pannello e tocca **Riprendi**. Può essere necessario riscaricare l’ultimo blocco.
3. Dilo verifica i nove file con SHA-256 e attiva Qwen. Durante la verifica finale la barra può apparire piena. Il primo messaggio richiede il caricamento in memoria. Puoi provare la chat in modalità aereo.
4. Se selezioni **Apple Intelligence**, i file restano sull’iPhone. **Elimina · Qwen 3** rimuove anche un download incompleto e ripristina il tutor Apple. Progressi e frasi restano disponibili. Su iOS 18, per le risposte generate occorre scaricare di nuovo Qwen.

Dilo usa la [conversione MLX a 4 bit](https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/tree/3b1b1768f8f8cf8351c712464f906e86c2b8269e) di [Qwen3-1.7B](https://huggingface.co/Qwen/Qwen3-1.7B) con ragionamento esteso disattivato. La generazione usa [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm/tree/2.31.3). Le prestazioni dipendono dalla memoria disponibile, dalla lunghezza del dialogo e dalla temperatura dell’iPhone. Le traduzioni e la valutazione del livello sono indicative, soprattutto per il cantonese e i livelli avanzati. La [licenza del modello](Dilo/Resources/Qwen-LICENSE.txt) è consultabile anche dal pannello del tutor.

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

## Letture e pronuncia

L’app genera localmente la traslitterazione del cirillico, il Pinyin con i segni di tono, il Jyutping con i numeri dei toni e il rōmaji con la segmentazione giapponese di Apple. Le letture automatiche possono essere imprecise per nomi propri, omografi, parole rare e testi parziali. Le letture non vengono aggiunte al testo inviato al tutor.

Per il cantonese il progetto include un adattamento dei dati aperti di [rime-cantonese di CanCLID](https://github.com/rime/rime-cantonese/tree/2376ee9cb7b0126b73a9ed07996e948e91e831f4). Vedi [attribuzione e licenza CC BY 4.0](Dilo/Resources/Jyutping-LICENSE.txt).

## Dati e limiti

Il riconoscimento vocale usa Speech e privilegia il dispositivo. Se necessario il sistema può inviare audio ad Apple per il riconoscimento. La disponibilità di dettatura e voci dipende dalla configurazione di iOS, dalla lingua e dalla rete. Se una voce manca, usa la chat o installa la voce nelle impostazioni di accessibilità di iPhone.

Le risposte, le traduzioni e le valutazioni di Qwen vengono generate sul dispositivo. Per ogni risposta Dilo prepara una sessione con una porzione degli ultimi 16 messaggi. Durante il corso valuta separatamente le parole dell’allievo e scarta le citazioni assenti o duplicate. Dopo una semplice presentazione come «My name is Luca» usa un suggerimento del corso. Per sei richieste comuni in italiano, tra cui «ho fame» e «vorrei un tavolo per due», Dilo include esempi già preparati nelle cinque lingue. Per le altre espressioni interroga il modello, che può sbagliare il significato o la lingua.

Il download contatta Hugging Face e la relativa rete di distribuzione dei file. Il testo delle conversazioni non viene inviato a Hugging Face. Il modello resta nei dati dell’app, escluso dal backup.

**Svuota la cache** rimuove traduzioni e letture temporanee e la cache URL. Per recuperare lo spazio del modello usa **Elimina · Qwen 3**. I dialoghi conservano fino a 80 messaggi ciascuno in memoria. Il passaggio dalla vecchia versione conserva progressi, lingue e frasi e rimuove l’abbinamento precedente dall’iPhone. Eventuali sessioni aperte in precedenza sul computer vanno gestite separatamente.

## Verifiche

Su Mac esegui `sh Tests/check.sh`. Lo script verifica la sintassi, le 500 combinazioni di lingua e lezione, i 1.500 recuperi mirati, le richieste di aiuto in 22 lingue, l’eliminazione delle frasi, la compatibilità con i vecchi dati e le regole di download e valutazione di Qwen. Le prove automatiche usano risposte di esempio. Il simulatore verifica l’interfaccia con il motore MLX disattivato. Per compilare anche l’app completa destinata al dispositivo usa `bash Scripts/build.sh`.

Su iPhone prova a interrompere e riprendere il download, riavvia l’app, invia un messaggio offline e cambia tutor durante un dialogo. Verifica che l’eliminazione del modello mantenga le frasi e i livelli.

Prima di distribuire prova su un iPhone con iOS 18 e su uno con l’ultima versione. Verifica un rifiuto dei permessi, un’interruzione audio, l’avviso di livello, la chiusura di una lezione, il cambio lingua durante una risposta, il riavvio dopo il salvataggio, l’assenza di rete e la lettura con VoiceOver. Confronta in particolare pronuncia e lessico di mandarino e cantonese.

## Riferimenti tecnici

- [SDK e versioni supportate da Xcode](https://developer.apple.com/xcode/system-requirements)
- [Lingue supportate da Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models)
- [Riconoscimento vocale sul dispositivo](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition)
