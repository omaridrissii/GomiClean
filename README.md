<p align="center">
  <img src="Resources/Tersivo.png" width="100" alt="Icona di Tersivo">
</p>

<h1 align="center">Tersivo</h1>
<p align="center">Manutenzione del Mac con anteprima e conferma.</p>
<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-252733">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138">
  <a href="LICENSE"><img alt="Licenza MIT" src="https://img.shields.io/badge/licenza-MIT-4258DD"></a>
</p>

Tersivo è un’app nativa in italiano per esaminare cache e log, disinstallare applicazioni e trovare file grandi. Funziona in locale, senza account, telemetria, servizi in background o dipendenze esterne.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/Panoramica-scura.png">
  <img src="docs/Panoramica.png" alt="Panoramica di Tersivo con scansione, CPU, memoria e disco">
</picture>

*Interfaccia SwiftUI con dati dimostrativi. [Tema chiaro](docs/Panoramica.png) · [Tema scuro](docs/Panoramica-scura.png)*

## Compilazione e installazione

Servono macOS 14 o successivo e Xcode con Swift 6, Swift Package Manager e gli strumenti da riga di comando selezionati. La build locale usa l’architettura del Mac.

```bash
git clone https://github.com/omaridrissii/Tersivo.git
cd Tersivo
swift test
./Scripts/build.sh
open dist/Tersivo.app
```

Per installare l’app, chiudila e trascina `dist/Tersivo.app` in **Applicazioni** nel Finder. Per modificare il codice apri `Package.swift` in Xcode. Lo script genera le diverse dimensioni dell’icona, assembla il bundle e verifica la firma locale ad hoc. Questa versione non dispone di firma Developer ID o notarizzazione Apple.

## Primo utilizzo

1. In **Panoramica**, seleziona **Avvia scansione**. Puoi annullare la ricerca. Al termine vedrai una stima dello spazio liberabile e gli eventuali avvisi.
2. In **Pulizia**, filtra per tipo o percorso. La lente mostra l’elemento nel Finder. Chiudi le app interessate prima di procedere.
3. Parti dalla selezione vuota. Spunta gli elementi che hai verificato e scegli **Rivedi selezione…**. Controlla tutti i percorsi, inclusi quelli nascosti da eventuali filtri.
4. Scegli **Annulla** oppure **Sposta nel Cestino**. In **Registro** trovi le conferme e gli esiti. Se un file è cambiato dopo l’anteprima, ripeti la scansione.

**Il Cestino resta sotto il tuo controllo.** Puoi recuperare gli elementi dal Finder prima di svuotarlo. La stima somma le dimensioni logiche dei file. Lo spazio effettivo recuperato può essere diverso, per esempio se più file condividono blocchi APFS.

## Strumenti e limiti della versione 0.1.0

| Vista | Cosa fa |
| --- | --- |
| Panoramica | Mostra CPU, RAM stimata, spazio disponibile e batteria, se presente. Campiona CPU e RAM ogni 3 secondi a vista attiva dopo la lettura iniziale. Aggiorna disco e batteria ogni 15 secondi al massimo. |
| Pulizia | Propone file di `~/Library/Caches` modificati almeno 7 giorni fa e file `.log` o `.log.gz` in `~/Library/Logs` modificati almeno 30 giorni fa. Esclude, fra gli altri, file nascosti, link, alcuni database e cartelle con identificativi riconosciuti di app aperte. |
| Applicazioni | Cerca bundle visibili in `/Applications` e `~/Applications`, incluse le sottocartelle immediate. Blocca app Apple riconosciute, app in uso, Tersivo, identificativi non validi o duplicati rilevati. Verifica prima l’app, poi gli eventuali residui selezionati. |
| File grandi | Cerca in una sottocartella personale scelta dall’utente, con soglia da 100 MB a 5 GB. Esclude Libreria e Applicazioni dell’utente, file nascosti e contenuto dei pacchetti. Nelle cartelle sincronizzate una modifica può propagarsi ad altri dispositivi. |

Ogni radice di scansione si ferma dopo 250.000 elementi esaminati o 5.000 risultati. Un avviso indica i risultati parziali. La disinstallazione esamina al massimo 400.000 voci e 128 livelli per pacchetto o cartella. I limiti possono escludere app molto grandi.

### Prima di disinstallare

Seleziona **Esamina**, poi spunta l’app. I residui sono facoltativi. Tersivo cerca corrispondenze esatte dell’identificativo in `Caches`, `Logs`, `Preferences`, `Saved Application State` e `Application Support` nella Libreria utente. Una corrispondenza è un indizio. **Le cartelle selezionate si spostano interamente e possono contenere dati personali o progetti.** Controllale nel Finder e conserva una copia dei documenti importanti.

Se il produttore offre un programma di disinstallazione, usalo per estensioni, servizi e altri componenti speciali. Tersivo non elimina automaticamente preferenze apparentemente orfane, componenti di sistema, contenitori di gruppo o portachiavi. La ricerca può omettere percorsi inaccessibili, identificativi diversi o copie in altre posizioni.

### Permessi e privacy

Inizia con i permessi ordinari. Se una cartella è inaccessibile, consulta **Permessi** per aprire le impostazioni di macOS. L’accesso completo al disco è facoltativo e concede privilegi ampi. Tersivo non tenta di elevare i privilegi né svuota il Cestino.

Il registro locale `~/Library/Application Support/Tersivo/Operations.jsonl` contiene data, percorsi completi, conferme ed esiti. Il file si aggiorna in append, senza rotazione automatica. La vista legge al massimo le ultime 500 voci nei 512 KiB finali. Evita di pubblicarlo. Se il registro non è scrivibile, gli spostamenti si fermano.

## Progetto

- [Analisi clean-room, fonti e criteri di sicurezza](docs/Analisi.md)
- [Struttura del codice e guida ai contributi](CONTRIBUTING.md)
- [Origine dell’icona e prompt](docs/Icona.md)
- [Licenza MIT](LICENSE)
