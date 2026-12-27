# Cliamp Visualizer & Switcher (`io.github.zfrench661.cliamp`)

![Cliamp Default Theme preview](preview.png)

![Cliamp TUI Mode preview](preview-tui.png)

An Omarchy shell bar widget (`omarchy-shell` / Quickshell) featuring a live PipeWire/Pulse FFT audio visualizer with all 45 Cliamp presets, Default & terminal-native **TUI** themes, optional live popup visualizer backdrop, full keyboard navigation, customizable global Hyprland shortcut, MPRIS transport controls, scrolling now-playing track info, and a scrollable popup switcher for [cliamp](https://github.com/bjarneo/cliamp) queues, playlists, artists, and albums across Spotify, Local, Navidrome, Radio, Podcasts, and YT Music.

## Features

- **Default & Terminal-Native TUI Modes** — switch live in Settings between the classic Omarchy **Default** theme (rounded cards, album artwork, brand-icon tabs) and **TUI Mode** (classic `cliamp` terminal interface in `JetBrainsMono Nerd Font`, sharp `0px` borders, art-free compact lists, borderless glassy quickbar with transport controls, and live desktop color matching).
- **Optional Live Popup Visualizer Backdrop** — toggle real-time PipeWire FFT visualizers on or off independently for either **Default** or **TUI** mode, rendering behind the popup and Now-Playing header in your active Omarchy desktop colors (automatically pauses when the popup closes).
- **Full Keyboard Control & Built-In Shortcut Sheet** — browse tracks (`↑`/`↓`, `j`/`k`, `g`/`G`), scroll up past track 1 to focus **Play all**, press `Enter` to play/open, `Space` to play/pause, `←`/`→` to seek, `Tab`/`1–9` to switch tabs, `/` to search, `f` to cycle podcast filters, `v` to cycle visualizers, `,` to open Settings, and view every binding anytime via **Keyboard Controls** in Settings.
- **Customizable Global Open-Popup Shortcut** — optional (off by default) Hyprland keybinding (default `SUPER + SHIFT + M`) with an interactive key recorder in Settings that binds live without touching `~/.config/hypr/bindings.lua` and always opens cleanly on your main display in multi-monitor setups.
- **Live audio visualizer with all 45 Cliamp presets** (`Rain`, `Bars`, `ClassicPeak`, `ClassicLED`, `Bricks`, `Wave`, `Mirror`, `Stereo`, `Flame`, `Matrix`, `Sakura`, `Heartbeat`, `Omarchy`, `WaveSheet`, `IonCloud`, `None`, and more) powered by `parec` (`@DEFAULT_MONITOR@`) and a lightweight Python/NumPy FFT stream — syncs directly with Cliamp's active visualizer setting and pauses automatically when set to `None`, hidden, locked, or covered by a fullscreen window.
- **Horizontal & vertical bar support** (`top`, `bottom`, `left`, `right`) with `fixedEdge`-aware alignment and transparent bar contrast via `bar.barForeground`.
- **MPRIS transport & responsive marquee** right in the bar (Previous / illuminated theme-accent Play-Pause / Next, optional compact rounded album artwork thumbnail, mouse wheel to skip, left-click to open the popup, right-click to open the Cliamp TUI) — automatically scales the visualizer, spacing, and track text to the available bar space on any monitor or laptop layout so it never overlaps neighboring bar widgets.
- **Seamless First-Time Sign-In & Agent-Assisted Setup** — fresh Omarchy installs always show **Spotify**, **YT Music**, and **Navidrome** tabs with inline Sign-In cards (even before `cliamp` is running), 1-click YouTube Music browser-cookie connect, inline Navidrome login with live connection verification, a toolbar **Accounts** manager, and a built-in **Agent-Assisted Setup** launcher with tailored click-by-click prompts for **Spotify**, **YouTube Music**, **Spotify + YouTube**, and **Navidrome** that auto-detects installed AI coding agents (`Claude Code`, `Codex`, `Antigravity`, `Pi`, `OpenCode`, `Gemini CLI`) and automatically opens the required setup webpages (`developer.spotify.com/dashboard`, `music.youtube.com`, etc.).
- **Album & artist artwork everywhere** — prominent `78×78` album cover & interactive seek bar in the Now-Playing header, most-played song album artwork previews on playlists (auto-hydrated in the background), circular artist portraits on Navidrome, cover thumbnails in Queue & track lists, album cover in Album drill-down headers, and an optional compact thumbnail in the horizontal bar (falls back cleanly to themed icons when unavailable).
- **Scrollable Cliamp popup switcher** with brand-icon tabs (mouse wheel, trackpad swipe, drag, and `<` / `>` arrow buttons), Queue / Spotify / Local / Navidrome (Artists / Albums / Playlists) / Radio / Podcasts / YT Music browsing, live search (including artist chronological discographies and unified Spotify / YouTube / RSS podcast shows & episodes), playlist creation/deletion/sorting/drag-reordering, non-destructive hide/unhide for tracks and playlists, full playlist/album playback context with a clean Queue tab, right-click Watch/Listen on source, in-popup Settings gear button, shuffle, repeat, and refresh.

## Dependencies & Manual Setup

- Omarchy 4.5 / 4.6+ (`omarchy-shell`)
- [`cliamp`](https://github.com/bjarneo/cliamp) (with remote IPC enabled)
- `python3` and `python-numpy`
- `parec` (from `libpulse` / `pipewire-pulse`)
- Optional: `~/.local/bin/cliamp-open` (falls back to `omarchy-launch-tui --title=cliamp cliamp`)

Install the system dependencies on Arch / Omarchy before adding the plugin:

```bash
sudo pacman -S --needed python python-numpy libpulse
```

Then install `cliamp` (see the [cliamp repository](https://github.com/bjarneo/cliamp) for installation instructions) and ensure remote IPC is enabled in `~/.config/cliamp/config.toml`.

## Installation

### Via Omarchy CLI (recommended)

```bash
omarchy plugin add https://github.com/zfrench661/omarchy-cliamp --enable
omarchy bar put io.github.zfrench661.cliamp --section left
```

### From a local checkout

```bash
cp -r . ~/.config/omarchy/plugins/io.github.zfrench661.cliamp
omarchy plugin validate ~/.config/omarchy/plugins/io.github.zfrench661.cliamp
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.zfrench661.cliamp
omarchy bar put io.github.zfrench661.cliamp --section left
```

## Usage

- **Left-click** the visualizer or track label: open/close the Cliamp switcher popup.
- **Right-click** the visualizer: open the **Visualizer preset dropdown** with miniature graphic previews for all 45 Cliamp presets (hover any preset to animate its preview, click to switch live).
- **Right-click** the track label (or bar album art): open the bar options menu to **Open Cliamp**, open **Settings…** (toggle bar album art, audio visualizer, track marquee scrolling, bar track width, popup window scale, player tab icons vs labels, and clear cache — saved per machine), or jump to **Accounts & Services…**.
- **Scroll or middle-click** on the visualizer: quick-cycle through all 45 Cliamp visualizer presets live (syncs with Cliamp).
- **Mouse wheel** on the track label (or vertical bar play button): previous / next track.
- **Inside the popup**:
  - Scroll the source tabs left/right with the mouse wheel, trackpad swipe, or `<` / `>` arrow buttons.
  - **Click and drag** any tab (including **Queue**) left or right to reorder your bar (order is saved automatically).
  - **Right-click** any source tab (or the source bar) to open a menu to **remove** a source, **add** any provider available in `cliamp` (e.g. Radio, Podcasts, YouTube, Navidrome, Spotify, Local), or **reset** defaults.
  - **Easy First-Time Sign-In, Accounts & Agent-Assisted Setup:** Fresh installs automatically show a guided Sign-In card on any unconnected tab (**Spotify** guided login / Spotify Connect pairing, **YouTube Music** 1-click browser cookie connect with auto-detected browsers, and **Navidrome** inline server URL/username/password login with live connection test), even before `cliamp` is running. Click the toolbar **Accounts** button (or right-click any source tab → **Accounts & Services…** / **Agent-Assisted Setup…**) anytime — **Agent-Assisted Setup** includes tailored setup prompts for **Spotify**, **YouTube Music**, **Spotify + YouTube**, and **Navidrome** that you can launch directly in your installed AI coding agent (`Claude Code`, `Codex`, `Antigravity`, `Pi`, `OpenCode`, `Gemini CLI`) or copy with one click.
  - **Hover** over any control or button (refresh, shuffle, repeat, transport, tabs, quick-play) to see a tooltip.
  - **Search** directly on the **Spotify**, **Navidrome**, **YouTube / YT Music**, and **Podcasts** tabs (type to search with debounce or press Enter; searching an artist on **Spotify**, **Navidrome**, or **YouTube / YT Music** surfaces matching artists at the top and clicking an artist lists their albums in chronological release order; on **Podcasts**, searching returns both **Spotify / YouTube / RSS shows** and **individual episodes** with `All / Spotify / YouTube / RSS` filter pills, `+` or right-click to **Add to Podcasts** organized by creator, click any saved show to browse all its episodes on that platform, and right-click to **Remove from Podcasts**; use the **Sort** button or drag a saved podcast's left icon up/down to sort by creator, Name (A–Z / Z–A), or custom order).
  - **Create, sort & manage playlists** right inside **Spotify**, **Navidrome**, **Local**, and **YouTube / YT Music** tabs — click the **Sort** button (or right-click any playlist → **Sort playlists…**) to switch between **Default order**, **Name (A–Z)**, **Name (Z–A)**, or **Custom order**, or **left-click and drag** the left `⋮⋮` drag handle beside each playlist's album artwork preview (which automatically reflects the album artwork of the most-played songs on that playlist, while the rest of the row scrolls normally); click the `+` button beside the search bar to create a new playlist, right-click any track in search or browse to **Add to playlist…**, right-click any track inside any playlist to **Hide from playlist** (skipped on Play all / Add all; click the compact `󰈉 N` pill in the playlist header to reveal and **Unhide** individual tracks or right-click to **Unhide all**), right-click any **Spotify** or **YT Music** playlist to **Hide playlist** (with a matching `󰈉 N` pill beside the search bar to reveal and restore hidden playlists), and **Delete playlist** on **Navidrome**, **Local**, & custom **YouTube** playlists (**Remove from playlist** on Local & custom YouTube tracks).
  - **Seek / progress bar** in the Now-Playing header for all music and podcasts — click anywhere or drag to scrub live (with elapsed/total timestamps) or scroll the mouse wheel over the bar to jump ±5s (±15s on long tracks/podcasts).
  - **Left-click** any song inside a playlist, album, or podcast show to play it with the rest of the playlist/album loaded in the background so **Previous**, **Next**, **Shuffle**, and **Repeat** work seamlessly—while keeping your **Queue** tab clean for only songs you explicitly add via **Play next** or **Add to queue**.
  - **Right-click** any song in the **Queue** tab for a context menu (**Play now**, **Play next**, **Remove from queue**, **Clear queue**).
  - **Right-click** any track, album, playlist, podcast episode, or the **Now-Playing** header → **Listen on Spotify / Navidrome / YT Music** or **Watch on Spotify / YouTube** to pause Cliamp and jump straight to the source (preserving your current playback timestamp on Spotify/YouTube videos and episodes).
  - **Right-click** any song (or playlist/album) in a provider list for a context menu (**Play now**, **Play next**, **Add to queue** / **Add all to queue**).
- **Toggle via IPC**:
  ```bash
  omarchy-shell -q shell toggle io.github.zfrench661.cliamp
  ```

### Optional bar setting (`shell.json`)

| Key | Type | Default | Description |
| --- | ---- | ------- | ----------- |
| `maxTrackWidth` | number (`80`–`520`) | `220` | Maximum horizontal width (in logical pixels) for the scrolling track title (always capped to available bar space). |
| `showBarArt` | boolean | `false` | Opt-in compact rounded album art thumbnail next to the track title in the horizontal bar (fetched via a destination-validated, transfer-capped local cache). |
| `popupScale` | enum (`auto`, `compact`, `normal`, `large`) | `auto` | Dynamically scale the Cliamp popup & visualizer menu to your monitor resolution and display scaling preset (`auto`), or lock to `compact`, `normal`, or `large`. |

## Updating

If installed via `omarchy plugin add`:

```bash
omarchy plugin update io.github.zfrench661.cliamp --yes
```

*(Omit `--yes` to inspect the full git diff before confirming; press `q` if the diff opens in a pager.)*

If UI changes do not appear immediately after updating (due to Qt QML caching), restart the shell:

```bash
omarchy-restart-shell
```

## Removal

```bash
omarchy bar remove io.github.zfrench661.cliamp
omarchy plugin remove io.github.zfrench661.cliamp
```

## License

MIT — see [LICENSE](LICENSE).
