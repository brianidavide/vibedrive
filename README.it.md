# vibedrive

**L'ambiente di vibecoding su un SSD esterno.** Si collega a un qualsiasi PC Linux x86_64, si fa doppio clic, si scelgono la CLI AI e il progetto, e si lavora. Il PC presta CPU, RAM, GPU, audio e schermo. Login, chiavi API, memorie e codice restano sul disco, cifrati, e viaggiano con il disco.

🇬🇧 [README in English](README.md)

> **Stato: giovane ma utilizzabile.** Funzionano la preparazione del disco e del PC, l'immagine del container e il launcher `▶ vibedrive`. Vedi [Tabella di marcia](#tabella-di-marcia) per i prossimi passi.

---

## Perché

Chi usa Claude Code, Codex, Gemini CLI e simili su più PC, su ogni PC finisce per reinstallare le CLI, rifare i login, copiare i file `.env` e perdere le memorie degli agenti. vibedrive mette tutto su un unico disco esterno:

- **Portatile:** stesso ambiente, stessi login, stesse memorie su ogni PC.
- **Isolato:** gli agenti AI girano in un container. Non vedono la home del PC né il suo motore di container: vedono solo il disco.
- **Hardware completo:** GPU (AMD, Intel, NVIDIA), audio, microfono e schermo (Wayland/X11) vengono collegati a ogni avvio, quindi app grafiche, browser e funzioni vocali funzionano.
- **Non lascia quasi niente sul PC:** Podman, il comando `vibedrive` e l'immagine del container, che si può rimuovere dal menu.

## Cosa serve

- Un SSD/NVMe esterno, meglio se USB 10 Gbps o più veloce, da 500 GB o più. **Verrà cancellato.**
- Uno o più PC Linux x86_64. Supportati in automatico: Arch/EndeavourOS/Manjaro, Debian/Ubuntu/Mint, Fedora, openSUSE. Windows e macOS non sono supportati: non aprono la partizione VIBE (LUKS2 + ext4) e il launcher usa GPU, Wayland/X11 e PipeWire di un PC Linux. Da Windows e macOS si legge solo la partizione DATI. Versioni per Windows o macOS non sono previste; il repository è pubblico e chi vuole può lavorarci.
- Internet la prima volta su ogni PC, per scaricare l'immagine. Dopo funziona anche offline, grazie a una copia di riserva sul disco.

## Cosa sta dove

| Livello | Dove | Cosa | Viaggia con il disco? |
|---|---|---|---|
| **Immagine** | su ogni PC, scaricata da `ghcr.io/brianidavide/vibedrive` | strumenti di sistema uguali per tutti: git, gh, compilatori, Python/Go/Rust/Node, mise, Qt 6, Chrome (con uBlock Origin Lite e Privacy Badger), [Reasonance](https://github.com/RSNNC/reasonance-build), Wine, Podman, schermi virtuali e registrazione | non serve: è uguale ovunque |
| **`home/`** | sul disco (cifrato) | le CLI AI scelte dall'utente, gli strumenti che cambiano spesso (es. wrangler), **tutti i login**, **le memorie degli agenti** (`~/.claude`, `~/.codex`…), le impostazioni | ✅ |
| **`projects/`** | sul disco (cifrato) | i repository e i loro `.env` | ✅ |
| **DATI** | sul disco, exFAT *non cifrato* (facoltativa) | archivio e scambio file con Windows/macOS. Nel container è in sola lettura, tranne la cartella `scambio/` | ✅ |

## Struttura del disco

```
DATI  (exFAT, facoltativa)    leggibile da qualsiasi sistema
VIBE  (LUKS2 + ext4)          al collegamento chiede la password
├── ▶ vibedrive               doppio clic per partire
├── setup-host.sh             prepara un PC (installa Podman ecc.)
├── vibedrive/                launcher, configurazione, copia di riserva dell'immagine, log
├── home/                     → /home/dev nel container
└── projects/                 → /workspace nel container
```

## Come si comincia

### 1. Preparare il disco (una volta)

```bash
git clone https://github.com/brianidavide/vibedrive
cd vibedrive
sudo ./prepare-disk.sh
```

Lo script elenca solo i dischi **esterni**, mostra cosa c'è su quello che scegli e chiede di digitarne il nome prima di cancellare. Poi fa scegliere la password di cifratura. **Se la password va persa, la partizione VIBE è irrecuperabile.**

### 2. Preparare ogni PC (una volta per PC)

Collegare il disco, aprire **VIBE** dal file manager (chiede la password), poi da quella cartella:

```bash
./setup-host.sh            # installa ciò che manca e fa un test con un container vero
./setup-host.sh --check    # controlla soltanto, non cambia niente
```

Installa Podman e il resto con il gestore pacchetti della distribuzione, configura i container senza root e il toolkit NVIDIA se serve, e controlla GPU, audio e schermo. Installa anche il comando `vibedrive` per il terminale (in `~/.local/bin`, senza permessi di amministratore). A scelta, aggiunge un'icona nel menu e un avviso "disco collegato, avvio vibedrive?". Si può rilanciare senza rischi.

### 3. Lavorare

Doppio clic su `▶ vibedrive` (il file manager può chiedere se *eseguirlo*: rispondere sì). Compare un riepilogo (PC pronto? immagine aggiornata? launcher aggiornato? spazio sul disco?). Se il PC non è ancora preparato, si offre di farlo lui.

La prima volta una procedura guidata chiede quali CLI AI e strumenti installare sul disco (Claude Code, Codex, Gemini CLI, Qwen Code, OpenCode, wrangler…), configura git e GitHub e guida i login. Poi: scegliere la CLI, scegliere il progetto (o crearne uno, o clonarlo da GitHub) e lavorare. Quando la CLI termina si torna al menu.

**Finestra o terminale:** il menu propone per primo [Reasonance](https://github.com/RSNNC/reasonance-build), una finestra con chat, anteprima e voce sopra le stesse CLI AI installate, con i loro login. Ogni CLI resta lì da usare nel terminale. Il menu mette per prima la cosa aperta l'ultima volta.

Riaprendo `▶ vibedrive` mentre è già aperto, si ottiene una seconda sessione nello stesso container. Ogni finestra è una sessione alla pari: chiuderne una termina solo la sua sessione, e il container si ferma quando si chiude l'ultima. Il ripristino o la rimozione dell'immagine dal menu aspetta che le altre finestre siano chiuse.

**Dal terminale:** `setup-host.sh` installa sul PC anche il comando `vibedrive`. Si scrive in un qualsiasi terminale: sblocca e monta il disco se serve e avvia il container. Lanciato dentro `projects/<nome>` sul disco, apre direttamente quel progetto; `vibedrive claude` (o `codex`, `reasonance`, …) salta anche il menu e la avvia subito lì.

L'elenco delle CLI installabili è in [`vibedrive/container/catalog.tsv`](vibedrive/container/catalog.tsv): per aggiungerne una basta una riga.

## Come funzionano gli aggiornamenti

- **Immagine:** GitHub Actions la ricostruisce ogni settimana, la prova e **la pubblica solo se il test passa**. Il launcher scarica le versioni nuove in background, e si può tornare a quella precedente.
- **CLI AI:** stanno in `home/` sul disco e vibedrive le aggiorna una volta al giorno (i loro aggiornamenti automatici interni sono spenti). Se un aggiornamento rompe qualcosa, si torna indietro.
- **Reasonance:** la prima volta che lo apri dal menu, vibedrive lo mette in `home/` sul disco (circa 45 MB). Da lì, a ogni avvio del menu, guarda su GitHub se c'è una versione nuova. La installa solo se la firma corrisponde alla chiave di Reasonance e se l'immagine ha le librerie che le servono. Da ⚙ Manutenzione si torna alla versione precedente, e l'aggiornamento automatico si ferma fino al giorno dopo. Finché non è sul disco, si apre la copia dell'immagine.
- **Launcher e script sul disco:** hanno un numero di versione in [`VERSION`](VERSION) (`AAAA.MM.GG.N`, vedi [CHANGELOG.md](CHANGELOG.md)). Quando su GitHub c'è una versione più alta, il launcher chiede prima di aggiornarsi e tiene la precedente in `vibedrive/previous/`.

## Link e pubblicità

- **I link** aperti dal container (login, `gh`…) vengono scritti nel terminale: con Ctrl+clic si aprono nel browser del PC, dove si è già collegati.
- **Privacy:** vibedrive spegne statistiche d'uso, segnalazioni di errori e invio dei feedback delle CLI, e tiene spenti connettori claude.ai, artifact e app di ChatGPT (interruttore in ⚙ Manutenzione). Se le tue conversazioni addestrano i modelli lo decide un'impostazione del tuo account online: il menu ti dice dov'è quando fai il login. Dove una CLI non ha un file di istruzioni personali, vibedrive ne scrive uno che chiede contraddittorio invece di complimenti e di dire cosa è stato verificato.
- **Spazio sul disco:** ⚙ Manutenzione → Libera spazio elenca quello che si può togliere senza perdere niente (cache di build, cache di download, worktree già su GitHub), dice quanto libera e chiede prima di togliere. Non tocca mai screenshot, prove, video o conversazioni.
- **La pubblicità** è bloccata in due modi: nel Chrome del container ci sono già uBlock Origin Lite e Privacy Badger della EFF. Una lista di circa 80.000 domini di pubblicità e tracciamento ([StevenBlack/hosts](https://github.com/StevenBlack/hosts)) è bloccata per tutti i programmi del container, compresi browser headless e scraper. Si spegne da ⚙ Manutenzione per provare analytics o annunci di un sito.

## Sicurezza

- VIBE è cifrata con LUKS2. La password si digita al collegamento e vibedrive non la salva da nessuna parte.
- Il container non vede la home del PC né il socket Podman/Docker del PC.
- Nel container c'è `sudo` senza password: il container *è* la sandbox.
- DATI non è cifrata: niente segreti né repository lì (exFAT non ha nemmeno permessi o symlink).
- Staccare il disco senza smontarlo può corrompere DATI (exFAT non ha journaling). Espellere sempre prima.

## Personalizzare

Fare un fork del repository e modificare `image/Containerfile`: la GitHub Action pubblica l'immagine come `ghcr.io/<tu>/vibedrive`. Il pacchetto deve essere **pubblico**, così i PC lo scaricano senza login.

## Tabella di marcia

- [x] Preparazione del disco (`prepare-disk.sh`)
- [x] Preparazione e controlli del PC (`setup-host.sh`)
- [x] Immagine del container con build settimanale, test e pubblicazione
- [x] Launcher `▶ vibedrive`: riepilogo, menu CLI e progetti, menu manutenzione
- [x] Primo avvio guidato: scelta delle CLI AI, login guidati, aggiornamento giornaliero con rollback
- [x] Copia di riserva dell'immagine sul disco
- [ ] Strumenti per i test "personas" (schermo virtuale, screenshot, input, video), Wine
- [ ] Container annidati (progetti docker-compose) e build per distribuzione
- [ ] Prova "PC pulito" seguendo solo il README

## Licenza

vibedrive: [MIT](LICENSE).

L'immagine contiene Reasonance, con la SANSEVIERIA Fair License 1.0 (gratis da usare e da ridistribuire); licenza e NOTICE sono in `/usr/share/licenses/reasonance-bin/` nell'immagine, il sorgente su [github.com/RSNNC/reasonance-build](https://github.com/RSNNC/reasonance-build).
