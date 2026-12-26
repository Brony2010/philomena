# Development Workflow

This document describes how this repository is maintained, how upstream changes are synchronized, and how local development is integrated.

## Branch Structure

This repository uses three primary branches:

| Branch          | Purpose                                                         | Updated by  |
| --------------- | --------------------------------------------------------------- | ----------- |
| `upstream-sync` | Mirror of the upstream GitHub repository                        | GitLab CI   |
| `master`        | Stable branch containing released changes                       | Maintainers |
| `development`   | Active development branch for local features, fixes and changes | Developers  |

### Branch Flow

The intended workflow is:

```text
GitHub upstream/master
        |
        v
   upstream-sync
        |
        v
   development
        |
        v
      master
```

Changes are promoted from `development` into `master` when they are ready for release.

## Upstream Synchronization

Upstream changes are synchronized automatically through GitLab CI using the scheduled `sync_upstream` job.

The job:

1. Fetches the latest changes from the upstream GitHub repository.
2. Checks out the local `upstream-sync` branch.
3. Resets the branch to `upstream/master`.
4. Force-pushes the updated branch to GitLab.
5. Pushes upstream tags to the GitLab repository.

The `upstream-sync` branch is intended to remain an exact mirror of upstream's `master` branch.

**Important:** Never make manual commits or local development changes directly on `upstream-sync`. Any changes not present in upstream will be overwritten by the next synchronization.

## Integrating Upstream Changes

When new upstream changes are available, review and integrate them into `development` before releasing them.

The recommended process is:

1. Wait for the scheduled synchronization to complete.
2. Review the changes on `upstream-sync`.
3. Create a Merge Request from `upstream-sync` into `development`.
4. Review and resolve any merge conflicts.
5. Merge the changes into `development`.

Alternatively, maintainers can perform this merge locally.

## Development Workflow

All local development should take place on the `development` branch.

Before starting new development, bring the latest changes from `master` into `development`.

```bash
git checkout development
git pull origin development
git fetch origin master
git merge origin/master
git push origin development
```

Develop features and fixes on `development`, committing and pushing changes as needed.

## Promoting Development Changes

When development changes are ready to be integrated:

1. Ensure `development` contains the latest changes from `master`.
2. Review and test the changes.
3. Review the proposed promotion and resolve any conflicts.
4. Promote the tested `development` commit to `master`, preferably with a fast-forward,
   and wait for its build pipeline to succeed.
5. Review the history for private information, run the `publish_source` job in
   that pipeline, and deploy the image tagged with the same `master` commit SHA.

If promotion creates a merge commit, use the resulting `master` commit's build and public source.
Verify that the published source matches the deployed image and publish it when the site goes live.

## GitLab CI

The GitLab CI pipeline is responsible for synchronizing upstream changes and building Docker images.

### Upstream Synchronization

The scheduled `sync_upstream` job:

- Runs only when the pipeline is triggered by a schedule.
- Uses the `alpine:latest` image.
- Installs Git before executing the synchronization.
- Clones the GitLab repository using `GITLAB_TOKEN`.
- Fetches changes from the upstream GitHub repository.
- Resets `upstream-sync` to `upstream/master`.
- Force-pushes the updated `upstream-sync` branch to GitLab.
- Pushes tags to the GitLab repository.

It does not automatically merge upstream changes into `master` or `development`. These integrations are deliberate maintainer actions performed through Merge Requests.

### Docker Image Builds

The `build` job builds and pushes Docker images for the `development` and `master` branches.

The job:

- Runs only when the commit is on the `development` or `master` branch.
- Uses the `docker:cli` image.
- Runs on GitLab runners tagged with `docker`.
- Logs in to the GitLab Container Registry using the CI registry credentials.
- Builds Docker images with `docker build --pull`.
- Pushes each image using the commit's short SHA and a branch-specific tag.

The build job uses a parallel matrix to build the following images:

| Image                 | Dockerfile                         |
| --------------------- | ---------------------------------- |
| `philomena-app`       | `docker/production/Dockerfile`     |
| `philomena-mediaproc` | `docker/mediaproc/Dockerfile`      |
| `philomena-web`       | `docker/production/web/Dockerfile` |

Each image is pushed to:

```text
$CI_REGISTRY_IMAGE/$IMAGE:$CI_COMMIT_SHORT_SHA
$CI_REGISTRY_IMAGE/$IMAGE:development  # development branch
$CI_REGISTRY_IMAGE/$IMAGE:latest       # master branch
```

Deploy using the short commit-SHA tag to ensure the image matches its public source.

### Publishing Source

The optional `publish_source` job runs manually in a `master` pipeline after the builds succeed.
It publishes that pipeline's commit and its full history to the configured public repository.
Set the GitLab CI variables `GITHUB_TOKEN`, `PUBLIC_REPOSITORY`, and `PUBLIC_BRANCH` before running it.
Store the token as a masked and hidden variable, and protect the branch and token.
Review every commit and its historical files for private information before publishing; the job does
not scan for secrets. It refuses to overwrite a public branch with different history. Migrating an
existing snapshot branch to reconstructed history requires a separate, carefully reviewed transition.

## Important Rules

- `upstream-sync` is managed exclusively by GitLab CI.
- Never commit local changes directly to `upstream-sync`.
- `master` is the stable release branch.
- `development` is the active development branch.
- Upstream changes flow from `upstream-sync` into `development`.
- Local development changes flow from `development` into `master`.
- Keep `development` regularly synchronized with `master` to minimize merge conflicts.
- Docker images are built and pushed automatically when changes are committed to `development` or `master`.
- Docker images are tagged with the commit short SHA and either `development` or `latest`, respectively.
- The Docker build job requires a GitLab runner tagged with `docker`.
- The scheduled synchronization job does not automatically integrate upstream changes into `master` or `development`.
