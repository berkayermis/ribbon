# Glossmark

Kindle for Mac için ekran üstü okuma asistanı. Ayrıntılar: [PLAN.md](PLAN.md). Güvenlik: [SECURITY.md](SECURITY.md).

## Derleme
```sh
brew install xcodegen      # bir kez
xcodegen generate
xcodebuild -project Glossmark.xcodeproj -scheme Glossmark -derivedDataPath build build
open build/Build/Products/Debug/Glossmark.app
```

## Test
```sh
xcodebuild -project Glossmark.xcodeproj -scheme Glossmark -derivedDataPath build test
```
