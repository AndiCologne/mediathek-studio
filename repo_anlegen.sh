#!/bin/zsh
# Veröffentlicht Mediathek Studio als öffentliches GitHub-Repo „mediathek-studio“.
# Kann mehrfach ausgeführt werden: legt das Repo beim ersten Mal an,
# danach werden nur neue Änderungen hochgeladen.
set -e
cd "$(dirname "$0")"
REPO="mediathek-studio"
BESCHREIBUNG="Moderne macOS-App für die Mediatheken von ARD, ZDF, arte und 3sat – finden, laden, platzsparend archivieren"

# Sicherheitsprüfung: der TMDB-Schlüssel darf nie ins Repo
if [[ -f .tmdb-schluessel ]] && ! grep -qx ".tmdb-schluessel" .gitignore; then
  echo "Abbruch: .tmdb-schluessel steht nicht in .gitignore." >&2; exit 1
fi

[[ -f LICENSE ]] || gh api /licenses/gpl-3.0 --jq .body > LICENSE
[[ -d .git ]] || git init -b main

git add -A
if git ls-files | grep -qE '(^|/)\.tmdb-schluessel$|Generiert/'; then
  echo "Abbruch: Schlüssel-Dateien wären im Commit." >&2; exit 1
fi
git commit -m "Mediathek Studio 0.3" || true

if gh repo view "$REPO" >/dev/null 2>&1; then
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "$(gh repo view "$REPO" --json url --jq .url).git"
  git pull --rebase origin main 2>/dev/null || true
  git push -u origin main
  gh repo edit "$REPO" --visibility public --accept-visibility-change-consequences >/dev/null 2>&1 || true
else
  gh repo create "$REPO" --public --source . --remote origin --push --description "$BESCHREIBUNG"
fi

gh repo edit "$REPO" --description "$BESCHREIBUNG" \
  --add-topic macos --add-topic swiftui --add-topic mediathek --add-topic ffmpeg \
  --add-topic ard --add-topic zdf --add-topic open-source >/dev/null
echo "Fertig: $(gh repo view "$REPO" --json url --jq .url)"
