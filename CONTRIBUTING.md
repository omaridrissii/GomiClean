# Contribuire a Tersivo

Apri una issue con versione di macOS, architettura, comportamento atteso e passi per riprodurre il problema. Usa nomi fittizi nei percorsi. Ometti registri personali, identificativi del dispositivo e screenshot con dati privati.

## Sviluppo

Apri `Package.swift` con Xcode e usa il target Tersivo. Il pacchetto richiede Swift 6 e macOS 14 o successivo. La UI è in italiano.

| Modulo | Responsabilità |
| --- | --- |
| [Tersivo](Sources/Tersivo) | Navigazione, stato osservabile, presentazione delle misure, selezione e conferma. |
| [SmartScan](Sources/TersivoCore/SmartScan.swift) | Sei fasi in sequenza, avanzamento cumulativo, misure e risultati parziali. |
| [ScanPolicy](Sources/TersivoCore/ScanPolicy.swift) | Criteri per i suggerimenti e verifica delle possibili preferenze orfane. |
| [SmartPlan](Sources/TersivoCore/SmartPlan.swift) | Categorie, selezione per elemento, conteggi e totale modificabile. |
| [ScanMotion](Sources/Tersivo/ScanMotion.swift) | Anello, contatori e risultato finale. Le animazioni non governano il motore. |
| [Scanner](Sources/TersivoCore/Scanner.swift) | Ricerca in sola lettura, filtri, interruzione e limiti per radice. |
| [AppCatalog](Sources/TersivoCore/AppCatalog.swift) | Inventario dei bundle, controlli di idoneità e associazione dei residui. |
| [Inspection](Sources/TersivoCore/Inspection.swift) | Identità dei file e impronta dei metadati delle cartelle. |
| [Trash e Journal](Sources/TersivoCore/Trash.swift) | Verifica della selezione, registrazione e spostamento nel Cestino. |
| [Metrics](Sources/TersivoCore/Metrics.swift) | Campionamento su richiesta delle risorse di sistema. |

## Verifiche prima di una pull request

```bash
swift test
swift test -c release
./Scripts/build.sh
open dist/Tersivo.app
```

- Per i test usa cartelle temporanee univoche, processi simulati e la funzione di spostamento iniettata. I test automatizzati devono lasciare intatti i dati reali dell’utente e il Cestino.
- Per una nuova regola di scansione aggiungi esempi inclusi ed esclusi, un link simbolico, un file modificato dopo l’anteprima e un caso senza conferma.
- Limita la preselezione di Smart Scan ai casi coperti da `Suggestions`. Mantieni vuota la selezione negli strumenti manuali. Preserva la conferma esplicita, il controllo dei percorsi e l’assenza di cancellazioni permanenti. Segnala ogni cambiamento a permessi o dati registrati.
- Per la UI verifica tema chiaro e scuro, finestra minima, navigazione da tastiera, annullamento e messaggi d’errore. Usa dati dimostrativi per le immagini.
- Per le prestazioni indica build, Mac, durata, numero di file e metodo di misura. Distingui memoria residente e memoria fisica attribuita al processo.

Descrivi nella pull request il problema, le modifiche, i test eseguiti e i limiti rimasti. Includi soltanto codice e risorse originali o con licenze compatibili con la [licenza MIT](LICENSE).
