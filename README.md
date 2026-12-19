# Slopslayer 9000: Revenge of the Autocomplete

A turn-based roguelite RPG that runs in the browser. Pick a class, travel an endless generated road and kill each new version of the AI using the gear it generates for you. It never ends; see how deep you get.

- Describe the item you want at the forge in plain words. The words steer its type, stats, rarity and powers. Ask for too much and it comes out nerfed.
- Three classes, each with a three-branch ability tree and rolled skill augments
- Seven weapon types that change how you strike, and powers on rare gear
- Paper-doll inventory, backpack, shop and augments
- Endless: a new map every fifteen stops, and a stronger AI each time
- Bosses roll their abilities from the whole pool of class talents, gear powers and skill augments
- Permanent talent trees per class, filled with points from class experience earned run by run
- A generated soundtrack every run

Everything is in `index.html`; there is no build step. Open the file, or serve the folder with any static server.

## Layout and deploy
- `site/` is the game, one self-contained `index.html`.
- `infra/` is the Terraform for https://slopslayer.ygrz.me (private S3 bucket, CloudFront, ACM, Route 53), the same layout as the christening and shower sites.
- `bootstrap/` is the one-time, admin-only stack for the GitHub Actions deploy role.
- First deploy: `scripts/first-deploy.sh` with admin AWS credentials. After that, pushes to `main` deploy themselves.
