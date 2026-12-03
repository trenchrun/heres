# Step 2 — The skill in parts, installed from the app

## Goal

Linking moves into a small `heres-links` skill. The `heres` skill triggers only when the user asks for Heres, and loads a short core with reference files read per task. The app bundles both skills and writes them into its Application Support folder at each launch. `heres-links` is hidden from Claude when the `links` setting is off, and `install.sh` links Claude Code's skills folders there.

## Files affected

- `skills/heres-links/SKILL.md` (new): the linking skill.
- `skills/heres/SKILL.md`: rewritten as the on-request core.
- `skills/heres/opening.md`, `skills/heres/notes.md`, `skills/heres/selection.md` and `skills/heres/reviews.md` (new): the reference files.
- `Sources/GitCore/AgentSettings.swift`: `AgentCosts` gains the skills' caps.
- `Tests/GitCoreTests/SkillTests.swift` (new): the caps and the skills' structure, read from `skills/` in the repo.
- `Sources/Heres/AgentSkills.swift` (new): writes the bundled skills into Application Support.
- `Sources/Heres/AppDelegate.swift`: writes the skills at launch with the stored `links` setting, and keeps the `AgentSkills` instance for step 4.
- `Tests/AppTests/AgentSkillsTests.swift` (new): writing, the frontmatter toggle and failures.
- `scripts/build.sh`: copies `skills/` into `Contents/Resources/skills`.
- `scripts/install.sh`: links both skills into `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills`, from Application Support.
- `README.md`: the skills paragraph.
- `CLAUDE.md`: the install line, and the `skills/` and `Sources/Heres` architecture lines.

## Change surface

### The skills

Each skill's frontmatter holds one-line `name` and `description` and nothing else. Heres adds `disable-model-invocation` itself.

- **`skills/heres-links/SKILL.md`** (`name: heres-links`):
  - **Description:** at most `AgentCosts.linksDescription` characters. It triggers on citing commits, ranges, files and diff lines as links that open in Heres, whenever the agent points the user at specific history in a Git repo.
  - **Body:** today's Linking section, self-contained:
    - `heres link` and `heres link diff`, and that they need no running Heres;
    - writing `[label](url)` outside backticks;
    - what to link;
    - chaining calls;
    - no links for uncommitted changes or ranges to the working tree.
  - **Size:** the file is at most `AgentCosts.linksSkill` bytes.
- **`skills/heres/SKILL.md`** (`name: heres`):
  - **Description:** at most `AgentCosts.skillDescription` characters. It triggers only on asks for Heres:
    - showing a commit, a range such as a branch's work, a file or lines, or the uncommitted changes in Heres;
    - being walked through changes with notes in Heres;
    - what the user selected in Heres ("this commit", "these lines");
    - waiting for a selection they will send;
    - a review sent from Heres, or waiting for one.
  - **Core:** at most `AgentCosts.skillCore` bytes.
    1. Heres in two sentences.
    2. Links in short: `heres link` and `heres link diff` syntax, `[label](url)` outside backticks, and no links for uncommitted lines. The full guidance is in `heres-links`, which may be turned off.
    3. When to use each command, and the file to read before using it:

       | When | Command | Read first |
       |---|---|---|
       | The user asks to see something in Heres | `heres`, `heres diff` | `opening.md` |
       | The user asks for a walk-through or notes in Heres | `heres notes` | `notes.md` |
       | The user refers to what they're looking at in Heres, or will send a selection | `heres selection`, `--wait` | `selection.md` |
       | A review: sent with a prompt, referred to, or awaited; replying | `heres review`, `--wait`, `reply` | `reviews.md` |

    4. A prompt's text introduced as sent from Heres is a Send. Read `selection.md` or `reviews.md` for its fields.
    5. Never open or post notes unprompted, even with `--background`.
    6. The exit codes 1, 2 and 3 and what to do with each. The command-specific messages stay in their reference files.
- **Reference files**, each at most `AgentCosts.skillReference` bytes. Their content moves from today's sections, with step 1's defaults:
  - **`opening.md`:** Opening, and Showing the uncommitted changes and ranges. Also that `heres diff` writes nothing, and that an open replaces what the window shows.
  - **`notes.md`:** Showing notes, writing notes, and that notes live in the window only. The errors that name a note's revision.
  - **`selection.md`:** Reading the selection, with `--all`, and Waiting for a Send.
  - **`reviews.md`:** Addressing a review, with `--all` and comments without `diffLines`, Replying to comments, and that a review lives in its window only. The errors of `heres review reply`.

### Caps

`AgentCosts` gains the caps below. They are characters for descriptions and bytes for files, and the Settings page shows them as tokens.

```swift
public static let linksDescription = 300
public static let linksSkill = 2_000
public static let skillDescription = 500
public static let skillCore = 4_000
public static let skillReference = 4_000
```

### Writing the skills

```swift
/// Writes the bundled Claude Code skills into Heres' Application Support folder, where `~/.claude/skills` links to them.
@MainActor
final class AgentSkills {
    static let names = ["heres", "heres-links"]

    /// `skills` in the state file's folder.
    static func folder(besides stateFile: URL) -> URL
    /// The skill text with `disable-model-invocation: true` as its frontmatter's last line, or unchanged when `modelInvocation`.
    static func skillText(_ text: String, modelInvocation: Bool) throws(GitError) -> String

    init(bundled: URL, folder: URL)
    /// The latest write's error message, nil after a success.
    private(set) var failure: String?
    /// Replaces each skill's folder with the bundled one, hiding `heres-links` from Claude when `links` is off; records and logs a failure.
    func install(links: Bool)
}

let skills = AgentSkills(bundled: Bundle.main.resourceURL!.appendingPathComponent("skills"), folder: AgentSkills.folder(besides: SelectionSnapshot.fileURL))
skills.install(links: settings.links)
```

- **`skillText` throws** naming the problem when:
  - the text doesn't open with a `---` frontmatter block closed by a `---` line;
  - or the frontmatter already sets `disable-model-invocation`.
- **`install`:**
  - It builds each skill in a temporary folder inside `folder`, then puts it in place of `folder/<name>` as a whole. A file the bundle no longer has is gone, and a missing destination is created.
  - A missing bundled skill, or one without `SKILL.md`, fails before anything is replaced, and leaves the installed skills as they were.
  - A failure sets `failure` to a message naming the path, and logs it with `NSLog`. A success clears it.
- **At launch:**
  - `applicationWillFinishLaunching` runs `install(links:)` with the stored `links`.
  - With an unreadable settings file, it uses the default, and the settings error shows in step 4's page.
  - It runs before any window opens.

### Build and install

- **`build.sh`** copies `skills/` to `Contents/Resources/skills`.
- **`install.sh`:**
  - It links `<config>/skills/heres` and `<config>/skills/heres-links` to `$HOME/Library/Application Support/<bundle id>/skills/<name>`, with the same config folders and refusals as today.
  - It reads the bundle id from `resources/Info.plist`'s `CFBundleIdentifier`.
  - It says the links resolve once Heres has run.
- **The README:**
  - The skills paragraph describes the two skills and what triggers each.
  - Heres writes them to its Application Support folder at each launch, and `install.sh` links them there.
  - Editing a skill in the checkout takes `install.sh` and a relaunch.
- **`CLAUDE.md`:**
  - The install line says it links the `heres` and `heres-links` skills from Heres' Application Support folder.
  - `skills/` becomes `skills/heres/` and `skills/heres-links/`, bundled in the app, which writes them to Application Support at launch.
  - `Sources/Heres` gains "writes the bundled skills to Application Support".

## Verification

- **`swift test --filter SkillTests`,** reading the skills from the repo root found through `#filePath`, as `AppIdentityTests` does:
  - Each skill's frontmatter has `name` equal to its folder and a one-line `description`, and no `disable-model-invocation`.
  - The descriptions and files are within their caps, and so is every other `.md` file in `skills/heres/`.
  - Every file `skills/heres/SKILL.md` names exists, and every file in the folder is named.
  - The core names `opening.md`, `notes.md`, `selection.md` and `reviews.md`.
- **`swift test --filter AgentSkillsTests`,** on temporary folders with a stub bundle:
  - Both skills are written.
  - `heres-links/SKILL.md` gains the line when `links` is off, loses it when on, and `heres` is byte-for-byte the bundle's.
  - A stale file in the destination is gone after `install`.
  - A missing bundled skill sets `failure`, naming it, and leaves the installed skills unchanged. The next successful install clears `failure`.
  - `skillText` throws on text without frontmatter, and on frontmatter that already sets the key.
- **The whole suite:** `swift test`.
- **`scripts/install.sh`:** the links point into Application Support. It doesn't launch Heres.
- **Launches, asked first:**
  1. Open Heres once.
     - `skills/heres` and `skills/heres-links` exist in its Application Support folder, without `disable-model-invocation`.
     - A new Claude Code session's `/skills` lists both.
  2. Quit Heres, set `"links": false` in `settings.json` (keeping a copy of the file), and relaunch.
     - `heres-links/SKILL.md` has the line.
     - A new session's `/skills` shows `heres-links` without its description in Claude's listing.
     - Restore the file.
- **Skill review:** read the core and each reference file against `heres --help` and step 1's behaviour.

## Left to later steps

- Changing `links` from the app, which rewrites `heres-links`, is step 4.
- Showing `failure` in the Settings page is steps 3 and 4.
