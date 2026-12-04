## ADDED Requirements

### Requirement: Project-specific web and app QA
Desktop SHALL create and run scenarios for independently configured web and app projects using each project's own target, source files and evidence.

#### Scenario: Start a web check independently of a connected device
- **WHEN** a user opens web QA from a project home
- **THEN** Desktop offers web templates, accepts that project's HTTP(S) URL and element locator, and creates the QA through the pinned Engine without requiring an APK, mobile device or app source tree.

#### Scenario: Switch project and resume its results
- **WHEN** the user moves from a device-specific QA to a web QA in another project, saves and returns
- **THEN** each QA retains its own saved inputs and result identity. The web project does not inherit the previous project's device or design-reference path.

### Requirement: Project terminal draft import
Desktop SHALL let the user choose Codex or Claude when creating or connecting a project, or defer the choice and open its terminal later.

#### Scenario: Create the first QA from a project terminal
- **WHEN** the project terminal opens for a connected project
- **THEN** its working directory is the project folder, with project instructions, a drafts directory and the available runtime contract identified by digest.
- **WHEN** the user selects an XML or JSON file from the top level of drafts through the import menu
- **THEN** Desktop validates it using the configured Engine before opening it as a project QA.

#### Scenario: Preserve a saved QA
- **WHEN** the imported name and source already exist in the current project
- **THEN** Desktop opens that QA. An invalid draft or an unsaved editor document leaves existing QA content intact.

### Requirement: Project voice plans and receipts
Desktop SHALL store a voice plan, any content-addressed WAV fixtures it references, and execution receipts in the connected project's audio-qa directory.

#### Scenario: Observe a speech or silence outcome
- **WHEN** a saved plan containing speech or silence ends in a device observation
- **THEN** Desktop checks the selected Android device and package, executes the steps in order and records their timing and observed outcome.
- **AND** a successful host audio output may support the input timeline. A claimed app recognition outcome requires its own device or service observation.

### Requirement: Project authoring files

The Desktop SHALL materialize versioned QA source and project authoring guides under the chosen project folder.

#### Scenario: Create and save a QA
- **WHEN** an author creates or saves a QA in a connected project
- **THEN** the source is available in a content-addressed file and the home shows its path

#### Scenario: Open an existing workspace
- **WHEN** a project has no folder mapping
- **THEN** it remains usable and offers an explicit folder connection

#### Scenario: Preview a local project folder
- **WHEN** the user chooses the parent folder in the creation dialog
- **THEN** the preview shows the selected location and explains when the guides and QA sources appear

#### Scenario: Prepare an AI authoring session
- **WHEN** the user requests an AI proposal or starts an AI terminal
- **THEN** the session receives the selected project's authoring guides while preserving its editing mode

### Requirement: Android device inspection
Desktop SHALL show the ADB connection state and let the tester inspect a selected authorized device while the requested package is in the foreground.

#### Scenario: Install a single APK on the selected device
- **WHEN** a tester selects one local APK, reviews its file name and the authorized device serial, and explicitly installs it
- **THEN** Desktop uses ADB install with replacement on that serial and reports the result. When the local Android SDK identifies the package, the tester can review its version and explicitly open the installed app from Checker.

#### Scenario: Open the installed app on an emulator
- **WHEN** the tester chooses to open the APK that Checker installed on the selected emulator
- **THEN** Checker resolves its launch activity for the current Android user, starts the matching package, and verifies its foreground identity. A launch failure keeps the installation available for retry on that device.

#### Scenario: Inspect captured design details
- **WHEN** the tester opens a captured screen or a comparison difference image
- **THEN** Desktop provides a full-window view with zoom, pan and fit controls while preserving the inspection and its selected baseline.

#### Scenario: Device changes or Android rejects the install
- **WHEN** the selected device or APK changes, authorization is lost, or the package manager rejects the build
- **THEN** the old confirmation cannot install the old selection, and Desktop reports actionable errors without uninstalling, requesting a downgrade or clearing app data

#### Scenario: Create a device-specific Android QA
- **WHEN** a tester inspects an installed app, selects a resource ID or accessibility ID found exactly once, supplies an independent expected text, and requests a new QA
- **THEN** the project stores an editable Android scenario, binds a local Appium configuration for that device and leaves execution to the tester

#### Scenario: Run an existing Android QA on a different connected target
- **WHEN** the tester selects an online phone or emulator from the Android editor
- **THEN** validation and execution use that target's explicit Appium device identifier, and saving the QA preserves its local selection
- **AND** other QA documents keep their device settings, and offline or unauthorized targets cannot be selected

#### Scenario: Only an accessibility ID is available
- **WHEN** no resource ID is available but a non-password element in the target package has a unique content description
- **THEN** the inspector offers that exact accessibility ID and stores the engine's accessibilityId strategy with the tester's independently entered expected text

#### Scenario: Unavailable or changing device
- **WHEN** a device is disconnected, unauthorized, offline or shows a different foreground package during inspection
- **THEN** Desktop reports the reason and discards the inspection; it cannot use stale evidence to create a QA

### Requirement: Visible Android device inventory
Desktop SHALL display its current Android targets on the local project home and in the Android editor.

#### Scenario: Discover connected Android targets before opening a test
- **WHEN** the tester opens the project home or an Android QA editor
- **THEN** the visible device row shows the model and connection state of physical devices and running emulators, updates after connection changes or manual refresh, and offers selection only for authorized online targets

#### Scenario: Run an Android QA from the ordinary Windows Checker
- **WHEN** the user runs a local Android QA and the default local Appium endpoint is offline
- **THEN** Checker starts the bundled service, allows time for UiAutomator2 installation and ends its own service when Checker closes

#### Scenario: Open a populated QA without a block composition
- **WHEN** the user opens a populated QA with no saved block assets or instances
- **THEN** the editor shows its existing source and validates and executes that document directly

#### Scenario: Observe the selected Android target while running QA
- **WHEN** the tester selects a connected device or emulator in an Android QA with a single eligible app
- **THEN** the editor can display non-overlapping, in-memory previews in a device pane, with a full-frame mosaic by default, without covering the pane when a run starts
- **AND** pausing or closing the pane cancels sampling, a change of device or target discards old frames, and protected screens are cleared

### Requirement: Project-owned web targets
Desktop SHALL use the URL, locator and input provided by the tester for a new web scenario.

#### Scenario: Start a web QA from either desktop template entry
- **WHEN** a tester creates a web QA from the project home or from the editor's file menu
- **THEN** the URL, target locator and input fields start empty and generation requires a valid web target

### Requirement: Android golden comparison
Desktop SHALL let a tester explicitly approve a named native capture and compare an independent capture in the same project against the approved pixel region.

#### Scenario: Inspect a visual change
- **WHEN** the selected device, app, OS, display configuration and resolution match an approved baseline
- **THEN** Desktop saves the actual and difference images, pixel counts and baseline digest and reports a difference if any pixel in the approved region changes

#### Scenario: Prevent a misleading comparison
- **WHEN** the baseline bytes have changed, the capture is reused or the device or display configuration is different
- **THEN** Desktop explains why no pass or fail result can be produced
