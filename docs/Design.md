# Manutenzione su macOS con Tersivo

## Metodo e flussi pubblici

Questa analisi clean-room usa le guide pubbliche di Apple e MacPaw. Le fonti documentano ciò che vede l’utente. Gli algoritmi interni, le regole proprietarie di selezione e l’architettura di CleanMyMac restano sconosciuti. Il progetto di Tersivo è indipendente.

Le guide di MacPaw descrivono una [scansione con riepilogo e revisione per categoria](https://macpaw.com/support/cleanmymac/knowledgebase/smart-care), strumenti distinti per [app installate e residui](https://macpaw.com/support/cleanmymac/knowledgebase/my-tools) e una [ricerca dei file voluminosi in una posizione scelta](https://macpaw.com/support/cleanmymac/knowledgebase/free-up-more-space). Il passaggio cruciale per Tersivo è la revisione. Un video da 8 GB e una cache da 8 GB occupano spazio, ma solo chi li usa può decidere se conservarli.

## Criteri di progetto

In Swift 6 per macOS 14 e successivi, l’interfaccia SwiftUI presenta le misure e raccoglie la selezione. Il motore di scansione legge i metadati fuori dal thread principale. Il componente che sposta i file interviene solo dopo la conferma esplicita. Questa separazione consente di provare le regole in cartelle temporanee, senza installare servizi in background o processi privilegiati.

### Cosa proporre e cosa escludere

Apple descrive la [destinazione delle sottocartelle di Library](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/MacOSXDirectories/MacOSXDirectories.html). Sono convenzioni. La posizione da sola non garantisce che un elemento sia sacrificabile. `~` indica la cartella Inizio dell’utente corrente.

| Percorso | Criterio prudente | Rischio da segnalare |
| --- | --- | --- |
| `~/Library/Caches` | Esaminare i file meno recenti. Chiudere prima le app interessate. | La ricostruzione può richiedere tempo, connessione o un nuovo download. |
| `~/Library/Logs` | Proporre registri datati, conservando quelli utili per indagini in corso. | Si può perdere la cronologia necessaria all’assistenza. |
| `~/Library/Preferences` | Valutare singolarmente le preferenze durante la disinstallazione o come possibili residui in Smart Scan. | Una copia dell’app su un disco scollegato può ancora usarle. |
| `~/Library/Application Support`, `Containers`, `Group Containers` | Escludere dalla pulizia generale. | Possono contenere progetti, database e [dati condivisi tra più app](https://developer.apple.com/documentation/xcode/configuring-app-groups). |
| Download o cartella scelta per i file grandi | Mostrare percorso e dimensione. Controllare l’originale prima di confermare. | Nelle cartelle sincronizzate una rimozione può propagarsi ad altri dispositivi. |
| `/Library/Caches` | Mostrare solo file dell’utente corrente di almeno sette giorni e richiedere la selezione individuale. | Alcuni file servono a più utenti. |
| Cartella temporanea personale restituita da Darwin | Limitarsi a file `.tmp` e `.temp` di almeno sette giorni. Escludere la cartella condivisa `/tmp`. | Un’app aperta a lungo potrebbe mantenere file temporanei attivi. |
| `/System`, resto di `/Library` e `/private/var`, altre utenze, backup | Lasciare la gestione a macOS o al produttore. | Anche un percorso scrivibile può contenere componenti necessari a più utenti. |

### Disinstallazione e residui

1. Individuare il pacchetto `.app` in `/Applications` o `~/Applications`. Chiudere l’app e verificare se offre una propria procedura. [Apple consiglia il programma del produttore](https://support.apple.com/it-it/102610) per gestire anche estensioni ed elementi di login.
2. Per un’app autonoma, leggere e convalidare il [CFBundleIdentifier](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleidentifier). Per `org.example.Note`, la corrispondenza esatta con `org.example.Note.plist` giustifica una verifica. `org.example.NoteSync.plist` va lasciato in sede. Più copie della stessa app potrebbero usare le medesime preferenze.
3. Lasciare all’utente la scelta dei residui. Se il pacchetto non viene spostato, preservare i dati correlati. Un inventario limitato a due cartelle non può certificare che una preferenza sia orfana. Evitare ricerche per somiglianza del nome e rimozioni automatiche di agenti, driver, portachiavi e servizi di sistema.

### Permessi, conferma e recupero

Una cartella inaccessibile rende la scansione parziale. Verificare prima **File e cartelle** in [Impostazioni di Sistema → Privacy e Sicurezza](https://support.apple.com/it-it/guide/mac-help/mchl211c911f/mac). L’accesso completo al disco è facoltativo e ampio, perché comprende anche dati privati come Mail e Messaggi. Valutarlo soltanto per esigenze concrete. Un errore di accesso può dipendere anche dai permessi del file. Mantenere sempre attiva la [protezione dell’integrità di sistema](https://support.apple.com/it-it/102149).

Tra anteprima e conferma un file può cambiare. Ricontrollare identità e percorso, scartare i collegamenti simbolici e segnalare eventuali errori per elemento. Se [FileManager](https://developer.apple.com/documentation/foundation/filemanager) non riesce a spostare un elemento nel Cestino, interrompere quel tentativo senza cancellarlo direttamente. Verificare il registro e recuperare dal Cestino eventuali elementi rimossi per errore prima di svuotarlo dal Finder. Lo spazio stimato può differire da quello recuperato anche dopo lo svuotamento, perché i [cloni APFS possono condividere blocchi](https://developer.apple.com/documentation/foundation/urlresourcevalues/maysharefilecontent).

## Monitoraggio leggero

La [guida Apple all’efficienza energetica](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/BestPractices.html) raccomanda di ridurre i timer e sospendere gli aggiornamenti invisibili. Un campionamento ogni pochi secondi durante la consultazione della panoramica evita di avviare continuamente comandi esterni o ripetere la scansione dei file.

| Misura | Lettura proposta | Interpretazione |
| --- | --- | --- |
| CPU | Differenza tra due campioni dei [contatori Mach](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/host_info.h). | Percentuale del tempo complessivo trascorso fuori dallo stato inattivo. Il primo campione serve da riferimento. |
| RAM | [Statistiche della memoria virtuale](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/vm_statistics.h) e dimensione delle pagine. | Stima dell’uso fisico. La pressione sulla memoria è una misura distinta. |
| Disco | [Capacità disponibile](https://developer.apple.com/documentation/foundation/urlresourcevalues/volumeavailablecapacity) e totale del volume che ospita la cartella Inizio. | Il valore descrive il volume, indipendentemente dai file selezionati. |
| Batteria | [Sorgenti di alimentazione IOKit](https://developer.apple.com/documentation/iokit/1523839-iopscopypowersourcesinfo). | Livello e stato di carica quando disponibili. L’assenza di batteria non equivale a carica zero. |

[MetricsSampler](../Sources/TersivoCore/Metrics.swift) stima la RAM sommando le pagine anonime al netto di quelle eliminabili, le pagine vincolate in memoria e quelle occupate dal compressore. Moltiplica la somma per la dimensione di una pagina e limita il risultato alla RAM fisica. Disco e batteria cambiano più lentamente, perciò il campionatore attende almeno 15 secondi tra due letture.

Per valutare i consumi, confrontare con Instruments una build Release in tre condizioni di pari durata, con panoramica attiva, finestra nascosta e scansione di una cartella di prova. Registrare CPU, memoria massima e risvegli del processo insieme al modello di Mac e alla dimensione della cartella.

## Smart Scan 0.2.0

Il motore percorre sei fasi in sequenza. Non attende il completamento delle animazioni. All’inizio di ogni fase e poi al massimo ogni 125 ms comunica alla UI la fase, il numero di elementi visitati e i byte individuati. L’anello riflette le fasi attraversate e non predice la durata residua. Durante la pulizia conta gli elementi elaborati sul totale confermato.

La selezione automatica segue i criteri di [ScanPolicy](../Sources/TersivoCore/ScanPolicy.swift). Un’estensione compatibile da sola non basta. I percorsi devono superare i controlli su tipo, anzianità, dimensione e indicatori di dati sensibili. Per le preferenze potenzialmente orfane, Tersivo confronta gli identificativi con l’inventario delle app, i processi attivi e le registrazioni di Launch Services. Ripete il controllo prima di spostare i residui selezionati. Un esito negativo non prova che una preferenza sia inutile.

Il pulsante **Pulisci ora** conferma esattamente la selezione del riepilogo. La schermata finale mostra il peso logico degli elementi effettivamente spostati, distinguendo gli errori dall’esito positivo. La ricostruzione delle cache e il recupero dei file spostati rimangono a carico delle app e del Finder.

### Prova di prestazioni della versione 0.2.0

Su Apple Silicon, macOS 27.2.1 e Swift 6.4.2, la suite ha superato 17 casi XCTest e 12 casi Swift Testing sia in Debug sia in Release. La verifica separata della UI ha usato il motore reale compilato con `-O`, una finestra SwiftUI di 1070 × 744 punti e cartelle di prova. Dopo due passaggi di riscaldamento sono state alternate sei scansioni per modalità, con la scena attiva in entrambi i casi. Nel controllo statico il programma di prova ha disattivato le animazioni tramite l’ambiente SwiftUI e le transazioni, senza cambiare le preferenze di macOS.

| Misura | Animazioni attive | Movimento disattivato |
| --- | ---: | ---: |
| Durata mediana dall’avvio alla disponibilità del riepilogo | 478,5 ms | 474,9 ms |
| 99º percentile dell’intervallo di un timer di prova sul thread principale, impostato a 8 ms | 16,6 ms | 36,0 ms |

Il campione era composto da 24.000 file sintetici da 1 KiB ripartiti in parti uguali tra cache utente, cache condivise, log, temporanei e Download. Un file ogni quattro aveva una data di modifica di circa 52 giorni prima. Ogni esecuzione ha prodotto 4.800 candidati e 3.600 suggerimenti. Il test ha verificato anche cinque spostamenti in una cartella temporanea che simulava il Cestino, il totale finale e l’annullamento di una nuova scansione.

La differenza tra le mediane è stata di circa 3,6 ms. Il timer misura la disponibilità del thread principale, senza misurare direttamente gli FPS. La prova non include il costo di un inventario reale di applicazioni, richieste di accesso del sistema o volumi remoti. La durata su altri Mac o con archivi differenti può cambiare.

## Verifiche sulla versione 0.1.0

- L’ispezione statica del solo `Info.plist` di Tersivo con [REA](https://github.com/morluto/rea) ha confermato il bundle `io.github.omaridrissii.Tersivo`, la versione 0.1.0, l’icona `Tersivo.icns` e la destinazione minima macOS 14. Il riferimento della sessione è `ev_9d647d8cb237e87fc3d6fac22e597374101f39209889bea6b3a645fd0dbdc349`. Il digest SHA-256 del plist è `22b920be000a7bd9113e590a02f869e183a3694065017ba2951b67bd50906222`. Questa verifica riguarda i metadati. REA non è richiesto per compilare o eseguire il progetto.
- Su Apple Silicon con macOS 27.2.1 e Swift 6.4.2 sono passati 21 test in Debug e in Release. La suite combina 17 casi XCTest e 4 casi Swift Testing. I test usano cartelle temporanee e spostamenti simulati. Una prova locale separata ha spostato un singolo file sintetico nel Cestino di macOS, lo ha ripristinato e ha verificato il contenuto e le due voci del registro.
- Nella prova di avvio Release con finestra inattiva, tre campioni di `ps` a 3, 6 e 9 secondi hanno riportato rispettivamente 103648, 103392 e 103280 KiB di RSS e 0,0% CPU. La RSS include pagine condivise. Il dato non misura i picchi durante la scansione, il costo in primo piano o l’impatto sulla batteria. Le letture di CPU, RAM, disco e batteria hanno restituito valori su questo Mac. Nessuna prova diretta su Intel o macOS 14.
- Il controllo dei percorsi usa descrittori con `O_NOFOLLOW_ANY`. Per app e cartelle associate verifica anche un’impronta SHA-256 dei metadati dei discendenti, senza seguire i collegamenti interni. I controlli riducono il rischio di spostare un elemento cambiato tra anteprima ed esecuzione. Resta un intervallo tra l’ultimo controllo e la chiamata a [trashItem](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)), che usa un percorso. Non c’è una transazione atomica tra più elementi. Se un residuo fallisce dopo lo spostamento dell’app, consulta il registro per ripristinare quanto necessario.
