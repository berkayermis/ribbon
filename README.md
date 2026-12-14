# Ribbon

Kindle for Mac için ekran üstü okuma asistanı. Ayrıntılar: [PLAN.md](PLAN.md). Güvenlik: [SECURITY.md](SECURITY.md).

## Derleme
```sh
brew install xcodegen      # bir kez
xcodegen generate
xcodebuild -project Ribbon.xcodeproj -scheme Ribbon -derivedDataPath build build
open build/Build/Products/Debug/Ribbon.app
```

## Test
```sh
xcodebuild -project Ribbon.xcodeproj -scheme Ribbon -derivedDataPath build test
```
