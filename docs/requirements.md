# DevBox requirements

## User workflows

- Capture clipboard history and recall items through the global shortcut.
- Search, pin, copy and organize favorites.
- Hide sensitive entries and display time-based verification codes.
- Compare text, format JSON, convert values and extract text from images.

See the [product overview](project-overview.md) for the Python implementation and [Swift UI plan](plans/swift/ui-plan.md) for design notes. These documents describe scope without guaranteeing feature parity.

## Development environment

- macOS 15 or later for the desktop apps. Accessibility permission is needed for automated paste.
- Python 3.11 is the documented development environment. Install [development dependencies](../python/requirements-dev.txt) from the Python directory. Packaging also uses Xcode command line tools for the native helper.
- Swift tools 6.2 or later and the macOS SDK are required by [Package.swift](../swift/Package.swift). The package uses Swift 5 language mode.
