# vibedrive

**Tutto il tuo ambiente di vibecoding su un SSD esterno.** Lo colleghi a un qualsiasi PC Linux, fai doppio clic, scegli la CLI AI e il progetto, e lavori. Il PC presta CPU, RAM, GPU, audio e schermo. Tutto ciò che è tuo (login, chiavi API, memorie, codice) resta sul disco, cifrato, e viene via con te.

🇬🇧 [README in English](README.md)

> **Stato: giovane ma utilizzabile.** Funzionano la preparazione del disco e del PC, l'immagine del container e il launcher `▶ vibedrive`. Vedi [Tabella di marcia](#tabella-di-marcia) per i prossimi passi.

---

## Perché

Usi Claude Code, Codex, Gemini CLI e simili su più PC. Su ogni PC finisci per reinstallare le CLI, rifare i login, copiare i file `.env` e perdere le memorie degli agenti. vibedrive mette tutto su un unico disco esterno:

- **Portatile:** stesso ambiente, stessi login, stesse memorie su ogni PC.
- **Isolato:** gli agenti AI girano in un container. Non vedono la home del PC né il suo motore di container: vedono solo il disco.
- **Hardware completo:** GPU (AMD, Intel, NVIDIA), audio, microfono e schermo (Wayland/X11) vengono collegati a ogni avvio, quindi app grafiche, browser e funzioni vocali funzionano.
- **Non lascia quasi niente sul PC:** solo Podman e l'immagine del container, che si può rimuovere dal menu.

## Cosa serve

- Un SSD/NVMe esterno, meglio se USB 10 Gbps o più veloce, da 500 GB o più. **Verrà cancellato.**
- Uno o più PC Linux x86_64. Supportati in automatico: Arch/EndeavourOS/Manjaro, Debian/Ubuntu/Mint, Fedora, openSUSE.
- Internet la prima volta su ogni PC, per scaricare l'immagine. Dopo funziona anche offline, grazie a una copia di riserva sul disco.

## Cosa sta dove

| Livello | Dove | Cosa | Viaggia con te? |
|---|---|---|---|
| **Immagine** | su ogni PC, scaricata da `ghcr.io/brianidavide/vibedrive` | strumenti di sistema uguali per tutti: git, gh, compilatori, Python/Go/Rust/Node, mise, Qt 6, Chrome (con uBlock Origin Lite e Privacy Badger), [Reasonance](https://github.com/RSNNC/reasonance-build), Wine, Podman, schermi virtuali e registrazione | non serve: è uguale ovunque |
| **`home/`** | sul disco (cifrato) | le CLI AI che scegli *tu*, gli strumenti che cambiano spesso (es. wrangler), **tutti i login**, **le memorie degli agenti** (`~/.claude`, `~/.codex`…), le impostazioni | ✅ |
| **`projects/`** | sul disco (cifrato) | i tuoi repository e i loro `.env` | ✅ |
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

Lo script elenca solo i dischi **esterni**, mostra cosa c'è su quello che scegli e chiede di digitarne il nome prima di cancellare. Poi ti fa scegliere la password di cifratura. **Se la perdi, la partizione VIBE è irrecuperabile.**

### 2. Preparare ogni PC (una volta per PC)

Collega il disco, apri **VIBE** dal file manager (chiede la password), poi da quella cartella:

```bash
./setup-host.sh            # installa ciò che manca e fa un test con un container vero
./setup-host.sh --check    # controlla soltanto, non cambia niente
```

Installa Podman e il resto con il gestore pacchetti della tua distribuzione, configura i container senza root e il toolkit NVIDIA se serve, e controlla GPU, audio e schermo. Installa anche il comando `vibedrive` per il terminale (in `~/.local/bin`, senza permessi di amministratore). Se vuoi, aggiunge un'icona nel menu e un avviso "disco collegato, avvio vibedrive?". Si può rilanciare senza rischi.

### 3. Lavorare

Doppio clic su `▶ vibedrive` (il file manager può chiedere se *eseguirlo*: rispondi sì). Vedi un riepilogo (PC pronto? immagine aggiornata? launcher aggiornato? spazio sul disco?). Se il PC non è ancora preparato, si offre di farlo lui.

La prima volta una procedura guidata chiede quali CLI AI e strumenti installare sul disco (Claude Code, Codex, Gemini CLI, Qwen Code, OpenCode, wrangler…), configura git e GitHub e ti accompagna nei login. Poi: scegli la CLI, scegli il progetto (o ne crei uno, o lo cloni da GitHub) e lavori. Quando la CLI termina torni al menu.

**Finestra o terminale:** il menu propone per primo [Reasonance](https://github.com/RSNNC/reasonance-build), una finestra con chat, anteprima e voce sopra le stesse CLI AI che hai installato, con i loro login. Ogni CLI resta lì da usare nel terminale. Il menu mette per prima la cosa che hai aperto l'ultima volta.

Se riapri `▶ vibedrive` mentre è già aperto, ottieni una seconda sessione nello stesso container.

**Dal terminale:** `setup-host.sh` installa sul PC anche il comando `vibedrive`. Lo scrivi in un qualsiasi terminale: sblocca e monta il disco se serve e avvia il container. Se sei dentro `projects/<nome>` sul disco, apre direttamente quel progetto; `vibedrive claude` (o `codex`, `reasonance`, …) salta anche il menu e la avvia subito lì.

L'elenco delle CLI installabili è in [`vibedrive/container/catalog.tsv`](vibedrive/container/catalog.tsv): per aggiungerne una basta una riga.

## Come funzionano gli aggiornamenti

- **Immagine:** GitHub Actions la ricostruisce ogni settimana, la prova e **la pubblica solo se il test passa**. Il launcher scarica le versioni nuove in background, e si può tornare a quella precedente.
- **CLI AI:** stanno in `home/` sul disco e vibedrive le aggiorna una volta al giorno (i loro aggiornamenti automatici interni sono spenti). Se un aggiornamento rompe qualcosa, si torna indietro.
- **Launcher e script sul disco:** hanno un numero di versione in [`VERSION`](VERSION) (`AAAA.MM.GG.N`, vedi [CHANGELOG.md](CHANGELOG.md)). Quando su GitHub c'è una versione più alta, il launcher chiede prima di aggiornarsi e tiene la precedente in `vibedrive/previous/`.

## Link e pubblicità

- **I link** aperti dal container (login, `gh`…) vengono scritti nel terminale: con Ctrl+clic si aprono nel browser del PC, dove sei già collegato.
- **La pubblicità** è bloccata in due modi: nel Chrome del container ci sono già uBlock Origin Lite e Privacy Badger della EFF, e una lista di circa 80.000 domini di pubblicità e tracciamento ([StevenBlack/hosts](https://github.com/StevenBlack/hosts)) è bloccata per tutti i programmi del container, compresi browser headless e scraper. Si spegne da ⚙ Manutenzione quando devi provare analytics o annunci del tuo sito.

## Sicurezza

- VIBE è cifrata con LUKS2. La password la digiti tu e non viene salvata da nessuna parte.
- Il container non vede la home del PC né il socket Podman/Docker del PC.
- Nel container hai `sudo` senza password: il container *è* la sandbox.
- DATI non è cifrata: niente segreti né repository lì (exFAT non ha nemmeno permessi o symlink).
- Staccare il disco senza smontarlo può corrompere DATI (exFAT non ha journaling). Espelli sempre prima.

## Personalizzare

Fai un fork del repository e modifica `image/Containerfile`: la GitHub Action pubblica l'immagine come `ghcr.io/<tu>/vibedrive`. Il pacchetto deve essere **pubblico**, così i PC lo scaricano senza login.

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
