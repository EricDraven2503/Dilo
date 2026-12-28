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

**Automatico** è la prima voce in **Impostazioni → Tutor IA**. Puoi selezionarla anche prima di installare Qwen. Dilo preferisce Apple Intelligence quando è disponibile e supporta le lingue richieste. Per le altre lingue, o su iOS 18, serve Qwen. Se manca, tocca **Scarica Qwen 3** sotto **Automatico** e conferma il download. La selezione rimane automatica anche dopo il download e alla riapertura dell’app. Puoi sempre scegliere uno dei due tutor manualmente.

Dilo usa la [conversione MLX a 4 bit](https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/tree/3b1b1768f8f8cf8351c712464f906e86c2b8269e) di [Qwen3-1.7B](https://huggingface.co/Qwen/Qwen3-1.7B) con ragionamento esteso disattivato. La generazione usa [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm/tree/2.31.3). Le prestazioni dipendono dalla memoria disponibile, dalla lunghezza del dialogo e dalla temperatura dell’iPhone. Le traduzioni e la valutazione del livello sono indicative, soprattutto per il cantonese e i livelli avanzati. La [licenza del modello](Dilo/Resources/Qwen-LICENSE.txt) è consultabile anche dal pannello del tutor.

## Uso e progressi

- La prima apertura usa l’inglese, la voce e il dialogo libero. L’interfaccia e la lingua delle traduzioni sono impostate sull’italiano. La traduzione si attiva col pulsante a sinistra.
- Tocca il microfono per iniziare. Toccalo di nuovo per concludere oppure fai una pausa di circa due secondi. Ogni registrazione dura al massimo 45 secondi. L’icona dell’altoparlante ripete o interrompe la risposta del tutor.
- **Tieni premuto il microfono per mezzo secondo**. Quando compare «Dimmi cosa vuoi tradurre», detta la frase nella lingua dell’app. Per esempio, puoi dire «Vorrei prenotare un tavolo per due». Puoi rilasciare il pulsante appena inizia l’ascolto. Con un altro tocco o una pausa la registrazione termina. Dilo ti insegna prima la frase nella lingua di studio e poi ne spiega l’uso nella lingua dell’app. Questa richiesta è sempre separata dalla lezione, anche dopo un errore, un nuovo tentativo o la riapertura della chat.
- Con un tocco breve parli nella lingua di studio. In chat puoi scrivere «Come si dice, vorrei un caffè» anche senza punto interrogativo. Se Dilo riconosce una frase in un’altra lingua, la tratta come una richiesta di traduzione. Contatore, obiettivi, valutazione e memoria della conversazione escludono sia la richiesta sia la spiegazione. Il riconoscimento automatico può essere incerto per nomi, espressioni brevi e parole condivise da più lingue. La pressione prolungata permette di chiedere una traduzione anche in questi casi. La traduzione automatica delle risposte del tutor mantiene la propria impostazione.
- L’onda mostra i picchi positivi e negativi dell’audio effettivo, dal microfono o dal mixer che riproduce la voce del tutor. Tocca il tracciato per riascoltare o fermare la voce e per terminare l’ascolto del microfono. Allarga o stringi due dita per regolare l’altezza visiva senza modificare il volume. Il grafico conserva in memoria circa un secondo di picchi. In assenza di segnale la linea è piatta.
- Il pulsante piccolo sopra il microfono passa alla chat. La nuvoletta grande segnala la modalità. In chat scrivi nel campo e invia con la freccia. Il testo tradotto appare in grigio sotto la risposta. In modalità vocale senti l’originale e, se attiva, leggi la traduzione.
- Le frasi in russo, mandarino, cantonese e giapponese mostrano sotto l’originale una lettura in caratteri latini dello stesso colore bianco. Le letture restano visibili anche con la traduzione attiva. Il riconoscimento parziale, la chat e le frasi salvate usano la stessa funzione di lettura. Il salvataggio conserva sempre la frase originale.
- Il dizionario mantiene intestazione, schede e posizione di scorrimento al cambio tra corso e frasi salvate.
- Il segnalibro memorizza l’ultima frase del tuo messaggio o della trascrizione, mantenendo punteggiatura e maiuscole. Una frase viene salvata una sola volta per intervento. Il dizionario ABC apre il corso e le frasi della lingua attiva. In **Frasi salvate** scorri da destra a sinistra e tocca **Elimina**. Uno scorrimento completo elimina subito la sola voce selezionata.
- Il corso comprende 20 conversazioni per livello. Ogni livello accetta le lezioni in ordine libero. Il passaggio al livello seguente avviene dopo aver completato tutte le 20 lezioni del precedente. Le lezioni anticipate rimangono verdi. Dopo la centesima il livello massimo resta C1.
- In **Dialogo libero** cominci tu. Puoi cambiare argomento e proseguire senza punteggio o limite di turni. Ogni lingua ha una chat libera e un tentativo separato per ciascuna lezione in corso.
- Se un passaggio è poco chiaro, tocca **Riformula la domanda**. Il tutor prova a fare una domanda più semplice sullo stesso argomento. In caso di successo sostituisce l’ultima battuta, conservando la bozza e il punteggio. L’altoparlante serve a riascoltare la stessa frase.
- Durante l’attesa puoi interrompere la risposta con la **×**. Dopo un’interruzione, **Riprova** invia di nuovo il messaggio con istruzioni diverse. Puoi anche chiudere l’avviso e aggiungere una precisazione. Fino alla risposta del tutor, più invii consecutivi contano come un unico intervento. Se manca solo la traduzione, **Riprova** ritenta esclusivamente quella.
- Apri una lezione con **Riprendi** per tornare alla conversazione in corso. La freccia accanto al contatore permette di ricominciare da capo dopo la conferma. Un tentativo già concluso si può ripetere senza perdere il completamento precedente.

## Come si svolge una lezione

I 100 scenari di `Dilo/Resources/Catalog.json` contengono ciascuno un ruolo, tre obiettivi osservabili e due possibili sviluppi. La stessa logica guida Apple Intelligence e Qwen sia a voce sia in chat. Il tutor tiene conto delle ultime battute per scegliere come continuare. Può rispondere a una richiesta, fare una proposta, chiedere un dettaglio o facilitare una risposta. Nel dialogo libero può anche lasciare spazio all’interlocutore dopo un commento.

Durante una lezione aperta la battuta termina con una domanda. Se manca, Dilo conserva la parte utile della risposta e chiede al modello di completarla. Filtra alcune ripetizioni e può ricorrere a una domanda di supporto se il modello insiste sullo stesso punto o si congeda in anticipo. Se il tutor non risponde, puoi continuare nella stessa chat.

Tocca il suggerimento sotto il titolo per aprire i tre obiettivi della lezione. Il bersaglio e il numero indicano quale stai esercitando. La lampadina accompagna le domande di approfondimento. Una spunta verde indica che la valutazione ha già riconosciuto una tua risposta. Il riferimento alla battuta resta disponibile anche durante una richiesta di aiuto, dopo una riformulazione o alla riapertura della chat.

Ogni obiettivo ha una domanda preparata nelle cinque lingue di studio. Il tutor apre la scena con la prima domanda e distribuisce le altre prima della prima verifica. Può anticipare un obiettivo se la conversazione ci arriva spontaneamente. Quando una domanda generata porta altrove, Dilo usa la domanda preparata per quel passaggio. Per esempio, al bar il tutor lascia a te la possibilità di chiedere il prezzo. Dopo ogni verifica parziale dà la precedenza a ciò che manca.

Con Apple Intelligence, a ogni turno Dilo ricostruisce la conversazione distinguendo le tue parole dalle risposte del tutor. Usa le battute accettate nella chat, escludendo i tentativi scartati e le parentesi «Come si dice…?». Nelle conversazioni lunghe seleziona i passaggi pertinenti entro lo spazio disponibile.

La valutazione cerca riscontri nelle tue risposte, anche se hai raggiunto gli obiettivi in ordine diverso. Vedere la domanda o il suggerimento non assegna punti. Il riepilogo usa gli stessi obiettivi mostrati durante la lezione. In italiano e inglese puoi leggerne la descrizione completa. Nelle altre interfacce il suggerimento indica l’azione nella lingua dell’app e l’elenco mostra le domande nella lingua che stai imparando.

Il contatore mostra gli interventi effettuati e il limite della lezione. Il modello valuta lo scambio in momenti precisi. Le spiegazioni richieste con «Come si dice…?» e le riformulazioni restano fuori dal conteggio.

| Livello | Controlli dopo gli interventi | Obiettivo |
| --- | --- | --- |
| A1 | 6, 8, 10 | Usare parole comuni e frasi brevi in una situazione concreta. |
| A2 | 8, 11, 14 | Collegare una scelta a una ragione o a un breve racconto. |
| B1 | 12, 15, 18 | Raccontare un’esperienza e reagire a un imprevisto. |
| B2 | 16, 20, 24 | Discutere un’obiezione e considerare un compromesso. |
| C1 | 20, 25, 30 | Riconoscere una sfumatura e adattare registro o prospettiva. |

Per passare servono almeno tanti interventi distinti quanti ne indica il primo controllo, con esempi verificabili delle tre abilità, un livello adeguato e risposte autonome. Una copia o una risposta ripetuta fa avanzare il contatore senza dare credito. Quando l’esercizio richiede di ricambiare una domanda, puoi usare la stessa formulazione del tutor. Solo una prova superata rende verde la lezione.

Ogni obiettivo riconosciuto resta associato al tuo intervento fino alla fine del tentativo, anche quando esci dalla chat. Se una verifica successiva è incompleta, le spunte confermate restano valide. Nei casi dubbi Qwen può esaminare separatamente una risposta e la domanda a cui si riferisce. Questo controllo aggiuntivo avviene sul dispositivo e può allungare l’attesa nei turni di valutazione.

Al limite il tentativo si chiude comunque. **Da ripetere** indica che manca almeno un requisito. **Valutazione non disponibile** indica che il tutor non ha potuto produrre una valutazione valida. Quando disponibile, il commento finale appare nella lingua di studio. La valutazione è indicativa e può contenere errori.

Per collaudare **Presentarsi**, rispondi «My name is Luca», saluta il compagno e fagli una domanda pertinente. Segui le sue risposte. Prova anche a chiedere una riformulazione, uscire e rientrare, interrompere la generazione e passare dalla voce alla chat. La prima risposta da sola non può concludere la lezione.

Con Qwen, se una verifica non restituisce un risultato leggibile, Dilo tiene conto degli obiettivi che hai già affrontato e continua la scena fino alla verifica successiva. Nella seconda lezione controlla anche le battute in cui hai indicato la città, il Paese e chiesto al vicino dove abita. Puoi dare città e Paese insieme. Se hai già fornito le tre informazioni, il dialogo può proseguire sul quartiere o su un incontro fino al primo controllo, dopo sei interventi distinti.

## Ascolto e frasi salvate

In modalità vocale la vista scorre fino ai controlli di ascolto quando arriva una risposta lunga o la sua traduzione. Con la tartaruga attiva vedi e ascolti solo la frase nella lingua di studio, a 0,7× della velocità del tuo livello. La lettura in caratteri latini rimane visibile. Se attivi la tartaruga mentre ascolti la frase, la voce rallenta senza ripartire. Se stai già ascoltando la spiegazione, Dilo la interrompe e riparte dalla frase da imparare. Disattiva la tartaruga e premi l’altoparlante per riascoltare la risposta completa a 1×.

Dilo ricorda due scelte indipendenti, una per il tocco breve sul microfono e una per la pressione prolungata. Conta il gesto con cui hai iniziato a parlare, anche se termini la registrazione con un tocco breve. Dopo l’aggiornamento il tocco breve conserva la velocità precedente e la pressione prolungata parte da 1×.

In **Frasi salvate** ogni riquadro indica la data e l’ora del salvataggio. Tocca l’altoparlante a destra per ascoltare la frase originale e toccalo di nuovo per interromperla. Le frasi nella lingua di studio seguono la velocità del tocco breve. Le frasi in italiano si ascoltano a velocità normale. Scorri da destra verso sinistra per mostrare **Elimina** su fondo rosso dentro il riquadro. Una passata completa elimina direttamente la frase.

Con **Traduzione automatica** attiva, Dilo traduce anche le frasi salvate che compaiono sullo schermo, nella lingua scelta in Impostazioni. Durante lo scorrimento Dilo aspetta che l’elenco si fermi prima di aggiornare le traduzioni. La traduzione appare in grigio. Se manca, puoi usare **Riprova** sulla singola frase. Le traduzioni delle frasi salvate restano in memoria finché usi quella coppia di lingue o svuoti la cache.

## Traduzione automatica

Dilo usa prima [Translation di Apple](https://developer.apple.com/documentation/translation/translationsession), indipendentemente dal tutor scelto. Quando attivi la traduzione, iOS può chiedere di scaricare le lingue della coppia. Per ottenere la traduzione di sistema conviene accettare. Una volta installate, le risorse restano gestite da iOS.

In caso di rifiuto Dilo evita di riproporre la richiesta durante lo stesso utilizzo della coppia. Puoi disattivare e riattivare la traduzione per riprovare. Se iOS non supporta la coppia, Dilo può passare dall’inglese usando il tutor e una coppia di sistema già installata. Questo passaggio intermedio resta invisibile e non richiede altri download.

Per le frasi ancora senza traduzione Dilo prova il tutor selezionato con il contesto vicino alla frase. Per alcune espressioni comuni inglesi sono disponibili traduzioni italiane già controllate. Se un passaggio diretto tra due lingue diverse dall’inglese produce testo inutilizzabile, il tutor può tentare un passaggio intermedio in inglese. La qualità del modello piccolo varia sensibilmente e può restare bassa, soprattutto con modi di dire, prezzi, orari e cantonese.

Il cambio della lingua di destinazione invalida le traduzioni in corso. Dilo scarta le traduzioni vuote, quelle con identificativi numerici alterati e alcuni casi di lingua errata. Gli errori di traduzione non interrompono la conversazione e non modificano il giudizio.

## Letture e pronuncia

L’app genera localmente la traslitterazione del cirillico, il Pinyin con i segni di tono, il Jyutping con i numeri dei toni e il rōmaji con la segmentazione giapponese di Apple. Le letture automatiche possono essere imprecise per nomi propri, omografi, parole rare e testi parziali. Le letture non vengono aggiunte al testo inviato al tutor.

Per il cantonese il progetto include un adattamento dei dati aperti di [rime-cantonese di CanCLID](https://github.com/rime/rime-cantonese/tree/2376ee9cb7b0126b73a9ed07996e948e91e831f4). Vedi [attribuzione e licenza CC BY 4.0](Dilo/Resources/Jyutping-LICENSE.txt).

## Dati e limiti

Il riconoscimento vocale usa Speech e privilegia il dispositivo. Se necessario il sistema può inviare audio ad Apple per il riconoscimento. La disponibilità di dettatura e voci dipende dalla configurazione di iOS, dalla lingua e dalla rete. Se una voce manca, usa la chat o installa la voce nelle impostazioni di accessibilità di iPhone.

Entrambi i tutor generano le risposte sul dispositivo. Nelle chat lunghe Dilo privilegia gli scambi recenti, l’inizio della cronologia disponibile, le correzioni e i dettagli pertinenti alla domanda. Anche quando rigenera una risposta mantiene il contesto selezionato. Per ricordare dati personali Qwen riceve le parole dell’allievo e, se servono a capire una risposta breve, le relative domande. Il tutor può ancora dimenticare dettagli o interpretare male un’intenzione. Per valutare legge l’intero tentativo in una o più parti. Dilo controlla che le citazioni provengano dall’allievo.

Per «Come si dice…?» sono inclusi esempi controllati nelle cinque lingue. Per altre espressioni, da iOS 26 Dilo può usare le lingue già installate in [Traduzione](https://developer.apple.com/documentation/translation/translationsession) senza chiedere download. Se la coppia manca, traduce il tutor. Qwen riceve compiti separati per la frase e la spiegazione. Dilo controlla le ripetizioni, la scrittura e la lingua della nota. Se la spiegazione resta inutilizzabile, conserva la frase e propone un breve esercizio nella lingua dell’app. Le formulazioni generate possono contenere errori anche quando superano questi controlli.

Il download contatta Hugging Face e la relativa rete di distribuzione dei file. Il testo delle conversazioni non viene inviato a Hugging Face. Il modello resta nei dati dell’app, escluso dal backup.

**Svuota la cache** rimuove traduzioni e letture temporanee e la cache URL. Per recuperare lo spazio del modello usa **Elimina · Qwen 3**. Dilo salva localmente testo e bozze delle chat libere e delle lezioni in corso in file protetti, esclusi dal backup. Ogni dialogo libero conserva fino a 80 messaggi. Le registrazioni audio e le traduzioni non entrano nei file delle chat. Una lezione conclusa esce dall’archivio. **Impostazioni → Cancella tutte le chat** rimuove le conversazioni di tutte le lingue, lasciando intatti progressi, frasi salvate e modello. Il passaggio dalla vecchia versione conserva progressi, lingue e frasi e rimuove l’abbinamento precedente dall’iPhone. Eventuali sessioni aperte in precedenza sul computer vanno gestite separatamente.

## Verifiche

Su Mac esegui `sh Tests/check.sh`. Lo script verifica la sintassi, le 500 combinazioni di lingua e lezione, 1.500 tentativi simulati con tre esiti, i recuperi da errori e scadenze, la riapertura delle chat, le richieste di aiuto in 22 lingue, l’eliminazione delle frasi, la compatibilità con i vecchi dati e le regole di download e valutazione di Qwen. Le prove automatiche usano risposte di esempio e una trascrizione di prova con i giudizi prodotti da Qwen. Vengono controllati anche il recupero delle domande, il passaggio da una lingua di traduzione all’altra e i risultati tardivi. I modelli di sistema e la qualità delle traduzioni vanno verificati su iPhone. Il simulatore verifica l’interfaccia con il motore MLX disattivato. Per compilare anche l’app completa destinata al dispositivo usa `bash Scripts/build.sh`.

Su iPhone prova a interrompere e riprendere il download, riavvia l’app, invia un messaggio offline e cambia tutor durante un dialogo. Verifica che l’eliminazione del modello mantenga le frasi e i livelli.

Prima di distribuire prova su un iPhone con iOS 18 e su uno con l’ultima versione. Verifica un rifiuto dei permessi, un’interruzione audio, l’avviso di livello, la chiusura di una lezione, il cambio lingua durante una risposta, il riavvio dopo il salvataggio, l’assenza di rete e la lettura con VoiceOver. Confronta in particolare pronuncia e lessico di mandarino e cantonese.

## Riferimenti tecnici

- [SDK e versioni supportate da Xcode](https://developer.apple.com/xcode/system-requirements)
- [Lingue supportate da Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models)
- [Riconoscimento vocale sul dispositivo](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition)
