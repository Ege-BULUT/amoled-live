---
name: remix-wallpaper
description: Take an existing amoled-live wallpaper, change it and publish it as a remix under the original, or publish an original. Covers finding one in the gallery, copying, editing, crediting, and what amoled publish sends where. Use for "make a version of", "change this wallpaper", "remix" and "publish".
---

# Remix and publish

A remix is linked under the original in the gallery. It needs no account, and the person can sign it with any name.

## Find and copy

```sh
amoled search castle night --without war --json
amoled remix keep-watch snow-watch --by "Any Name"
```

`remix` takes a gallery id or a local folder. It copies the source, sets `remixOf`, and gives it the new id. Do not remove `remixOf`: it is the credit, and the fingerprint chain depends on it.

## Change something that matters

Read the whole shader first, then decide on one clear idea: another season, another era, another behaviour. A colour swap alone is a slider setting, not a remix. Update `title`, `description`, `tags` and `poster` to describe the new one.

Then use the loop from the make-wallpaper skill: render, look, check.

`CC-BY-SA-4.0` originals need the same licence on the remix. Keep the others at least as open as the original.

## Publish

Publishing is public and lasting. Show the person a render, say which name will appear, and wait for a clear yes. Then:

```sh
amoled publish snow-watch
```

- **Remix:** goes to the relay, which opens a pull request. No account.
- **Original:** opens a pull request from the person's GitHub account through `gh`, and `author` must be that account's name.

It prints what it will send and asks once more. Use `--yes` only after the person agreed to this exact upload. The gallery shows the wallpaper after a maintainer merges it.
