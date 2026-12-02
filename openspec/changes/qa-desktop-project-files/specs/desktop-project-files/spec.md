## ADDED Requirements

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
- **THEN** Desktop uses ADB install with replacement on that serial, reports the result and lets the tester open the app manually

#### Scenario: Device changes or Android rejects the install
- **WHEN** the selected device or APK changes, authorization is lost, or the package manager rejects the build
- **THEN** the old confirmation cannot install the old selection, and Desktop reports actionable errors without uninstalling, requesting a downgrade or clearing app data

#### Scenario: Create a device-specific Android QA
- **WHEN** a tester inspects an installed app, selects a resource ID or accessibility ID found exactly once, supplies an independent expected text, and requests a new QA
- **THEN** the project stores an editable Android scenario, binds a local Appium configuration for that device and leaves execution to the tester

#### Scenario: Only an accessibility ID is available
- **WHEN** no resource ID is available but a non-password element in the target package has a unique content description
- **THEN** the inspector offers that exact accessibility ID and stores the engine's accessibilityId strategy with the tester's independently entered expected text

#### Scenario: Unavailable or changing device
- **WHEN** a device is disconnected, unauthorized, offline or shows a different foreground package during inspection
- **THEN** Desktop reports the reason and discards the inspection; it cannot use stale evidence to create a QA

### Requirement: Android golden comparison
Desktop SHALL let a tester explicitly approve a named native capture and compare an independent capture in the same project against the approved pixel region.

#### Scenario: Inspect a visual change
- **WHEN** the selected device, app, OS, display configuration and resolution match an approved baseline
- **THEN** Desktop saves the actual and difference images, pixel counts and baseline digest and reports a difference if any pixel in the approved region changes

#### Scenario: Prevent a misleading comparison
- **WHEN** the baseline bytes have changed, the capture is reused or the device or display configuration is different
- **THEN** Desktop explains why no pass or fail result can be produced
