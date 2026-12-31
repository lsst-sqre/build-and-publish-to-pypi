# build-and-publish-to-pypi

This is a [composite GitHub Action](https://docs.github.com/en/actions/creating-actions/creating-a-composite-action) for building a pure-Python package and publishing it to the [Python Package Index (PyPI)](https://pypi.org).

This action covers the two tasks that make up a PyPI release:

1. Build a Python package's distribution
2. Upload the distribution to PyPI, using PyPI's [trusted publishers](https://docs.pypi.org/trusted-publishers/) mechanism.

The action can run each task on its own, so that the build and the upload happen in separate jobs (recommended, see [Usage](#usage)), or both in a single step.
Both tasks are done with [uv](https://docs.astral.sh/uv/).

Uploads always use trusted publishing.
`v3` is the maintained major version. `v1`, which took a PyPI account token, and `v2` no longer receive updates.

> [!NOTE]
> Packages are built using the `--no-sources` option as recommended by the [uv documentation](https://docs.astral.sh/uv/guides/package/#building-your-package) to ensure that uv-specific configuration is not required.
> Packages must be compatible with PEP 517, which means they must have a `pyproject.toml` file that specifies the build backend in a `[build-system]` section ([see setuptools' tutorial on this](https://setuptools.pypa.io/en/latest/build_meta.html)).

> [!WARNING]
> **Building wheels for multiple platforms is not supported by this action.**
> If your package compiles extensions, you'll need to build your own multi-platform GitHub Actions job that builds a wheel on each platform.

## Usage

There are three steps for implementing this action: set up a trusted publisher on PyPI, set up the GitHub Actions environment, and add this action to your GitHub Actions workflow.

### Step 1. Set up a trusted publisher on PyPI

This action uses PyPI's trusted publisher mechanism.
Start by following the [PyPI documentation](https://docs.pypi.org/trusted-publishers/) to set up a trusted publisher for your PyPI project.
Note in particular the name of the environment and the workflow file.
In the example below, the environment is `pypi`.
The workflow file is the name of the YAML workflow file in your repository that contains the job that uploads to PyPI.

Always fill in the environment name.
PyPI then accepts uploads only from a job that runs in that environment, which is the job that Step 2 puts behind a reviewer.

### Step 2. Set up the GitHub Actions environment

In your repository's settings, create a GitHub Actions [environment](https://docs.github.com/en/actions/deployment/targeting-different-environments/using-environments-for-deployment).
The name of this environment must match the name you specified to PyPI.

Configure the environment so that an upload to PyPI is always approved by a person and can only start from a release:

- **Required reviewers** (required): add at least one person or team.
  The job that uploads to PyPI then waits until a reviewer approves it from the workflow run page.
  A reviewer can approve a release they made themselves, so leave "Prevent self-review" off unless you want a second person involved.
- **Deployment branches and tags**: choose "Selected branches and tags" and add a _tag_ rule that matches your release tags, for example `v*.*.*`, or `*.*.*` if your tags have no `v` prefix.
  The upload runs in the context of the release tag, not a branch like `main`, so a branch rule alone blocks it.
- **Allow administrators to bypass configured protection rules**: turn this off.

### Step 3. Add this action to your GitHub Actions workflow

Next, add a workflow that builds the package in one job and uploads it to PyPI in another:

```yaml
name: Publish

"on":
  release:
    types: [published]

permissions:
  contents: read

jobs:
  build:
    name: Build the distribution
    runs-on: ubuntu-latest

    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0 # full history for setuptools_scm
          persist-credentials: false

      - name: Build
        uses: lsst-sqre/build-and-publish-to-pypi@<commit SHA of v3.1.0> # v3.1.0
        with:
          mode: build

  pypi-publish:
    name: Upload release to PyPI
    runs-on: ubuntu-latest
    needs: [build]
    environment:
      name: pypi
      url: https://pypi.org/p/<your-pypi-project-name>
    permissions:
      id-token: write

    steps:
      - name: Publish
        uses: lsst-sqre/build-and-publish-to-pypi@<commit SHA of v3.1.0> # v3.1.0
        with:
          mode: publish
```

The `build` job runs your package's build backend and its build requirements, so it gets a read-only token and no access to PyPI.
It stores the distribution as a workflow artifact.
The `pypi-publish` job is the only one with the `id-token: write` permission and the `pypi` environment.
It checks out nothing: it downloads the artifact and uploads it to PyPI.

> [!NOTE]
> - The `mode` input is available from v3.1.0. See [Pinning the action](#pinning-the-action) for how to find the commit SHA of a release.
> - This workflow file must match the name of the workflow file you specified in PyPI as the trusted publisher workflow file.
> - Remember to set the `url` in the `environment` section to your PyPI project's URL.
> - Ensure the environment's `name` matches the name of the environment you specified in PyPI.
> - We recommend using GitHub Releases to trigger a PyPI release. To do this, use the `release` event with a type of `published` in the workflow's `on` section.
>   See _Dry-run mode for package validation_ below for how to run this action in a general Pull Request workflow without publishing to PyPI.
> - See [The uv version](#the-uv-version) for which version of uv builds and uploads the package.

## Pinning the action

Reference the action by the full commit SHA of a release, with the version in a trailing comment:

```yaml
- uses: lsst-sqre/build-and-publish-to-pypi@9918fc2efa968fb7682bf4b60b6484929e411be6 # v3.0.5
```

The upload step runs in a job that holds `id-token: write`, so it should run exactly the code that was reviewed for that release.
A commit SHA names one immutable commit.
The floating major tag (`v3`) moves with every release, and `lsst-sqre/build-and-publish-to-pypi@v3` picks up each new release without a change in your repository.

The SHA of each release is the commit its `vX.Y.Z` tag points to, shown on the [releases page](https://github.com/lsst-sqre/build-and-publish-to-pypi/releases) and by:

```sh
gh api repos/lsst-sqre/build-and-publish-to-pypi/commits/v3.0.5 --jq .sha
```

Let Dependabot keep the pin current.
With the version comment in place it updates the SHA and the comment together:

```yaml
# .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "monthly"
```

## Action reference

### Inputs

- `mode` (string, optional) what the action does. Default is `build-and-publish`.
  - `build-and-publish`: build the package and, unless `upload` is `false`, upload it to PyPI from the same job.
  - `build`: build the package and store the contents of its `dist` directory as a workflow artifact. Nothing is uploaded to PyPI.
  - `publish`: download that artifact and upload it to PyPI. Nothing is built, and the job needs no checkout. The upload fails if trusted publishing is not available to the job.
- `upload` (boolean, optional) a flag to enable PyPI uploads in the `build-and-publish` mode. Default is `true`.
  If `false`, the action still performs the package build to catch any build errors but skips the upload to PyPI.
  The `build` and `publish` modes ignore this input.
- `working-directory` (string, optional) the directory containing the package to build. Default is `.`.
  Not used in the `publish` mode.
- `artifact-name` (string, optional) the name of the workflow artifact that carries the distribution from a `build` job to a `publish` job. Default is `python-package-distributions`.
  Set it in both jobs if a workflow builds more than one package.
- `uv-version` (string, optional) the version of uv to install. See [The uv version](#the-uv-version) for the default.

### Outputs

No outputs.

### The uv version

Each release of this action pins the version of uv that it installs (currently 0.14.0), so that a build or an upload does not change because a new uv was released.
There are two ways to choose a different version:

- Set the `uv-version` input, for example `uv-version: "0.13.17"`.
- Set [required-version](https://docs.astral.sh/uv/reference/settings/#required-version) in the package's `pyproject.toml` or `uv.toml`.
  When one of those files, in the working directory or a directory above it, mentions `required-version`, the action leaves the choice to that setting: uv is installed from the `required-version` at the root of the repository if there is one, and otherwise the latest uv is installed.
  Use an exact requirement such as `==0.13.17` to keep the version fixed.

A `publish` job has no checkout, so it uses the `uv-version` input or the pinned default.
For the same reason, uv settings in `pyproject.toml` do not apply to the upload in that mode.

## Usage tips

### Using this action with job dependencies

Typically, you'll want to run the PyPI upload _after_ doing any tests.
In that case, add a `needs` field listing those other jobs:

```yaml
jobs:
  lint:
    {}
    # ...

  test:
    {}
    # ...

  docs:
    {}
    # ...

  build:
    {}
    # ...

  pypi-publish:
    runs-on: ubuntu-latest
    needs: [lint, test, docs, build]
```

### Dry-run mode for package validation

You only want to publish to PyPI in a release event, which is typically for GitHub Release publication or tag pushes.
You can still run this action in a general Pull Request workflow, however, to test and validate the package build without uploading to PyPI.
Run the default mode with the `upload` parameter toggled off:

```yaml
name: Python CI

"on":
  push: {}
  pull_request: {}

permissions:
  contents: read

jobs:
  test-package:
    name: Test PyPI package build
    runs-on: ubuntu-latest

    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0 # full history for setuptools_scm
          persist-credentials: false

      - name: Build
        uses: lsst-sqre/build-and-publish-to-pypi@9918fc2efa968fb7682bf4b60b6484929e411be6 # v3.0.5
        with:
          upload: "false"
```

Since `test-package` doesn't perform an upload to PyPI, it should not include the `pypi` environment or the `id-token: write` permission.
Unlike the `build` mode, it stores no artifact.

### Releasing on a tag push

Instead of using GitHub Releases, you can also trigger a PyPI release on a tag push.
This changes the `on` section of the workflow from Step 3:

```yaml
"on":
  push:
    tags:
      - "*"
```

The `build` and `pypi-publish` jobs stay the same.

### Building and publishing in one job

The default `build-and-publish` mode builds the package and uploads it to PyPI in a single step, as earlier releases of this action did:

```yaml
jobs:
  pypi-publish:
    name: Upload release to PyPI
    runs-on: ubuntu-latest
    environment:
      name: pypi
      url: https://pypi.org/p/<your-pypi-project-name>
    permissions:
      id-token: write
    if: github.event_name == 'release' && github.event.action == 'published'

    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0 # full history for setuptools_scm
          persist-credentials: false

      - name: Build and publish
        uses: lsst-sqre/build-and-publish-to-pypi@9918fc2efa968fb7682bf4b60b6484929e411be6 # v3.0.5
```

This mode remains supported, but the package's build then runs in the job that can upload to PyPI.
Prefer the separate `build` and `publish` jobs from Step 3 for new workflows.

## Developer guide

This repository provides a **composite** GitHub Action, a type of action that packages multiple regular actions into a single step.
We do this to make the GitHub Actions of all our software projects more consistent and easier to maintain.
[You can learn more about composite actions in the GitHub documentation.](https://docs.github.com/en/actions/creating-actions/creating-a-composite-action)

### Lint hooks

[prek](https://github.com/j178/prek) runs the hooks in `.pre-commit-config.yaml`, in the `Lint` workflow and in your clone.
`make init` installs prek and the git hook that runs the hooks at each commit.
To run every hook on every file, as the `Lint` workflow does, run `prek run --all-files`.

The prek version is pinned in `.github/requirements/prek.txt`, which both the `Lint` workflow and `make init` read.
Dependabot updates that pin.

Each hook repository is pinned to a commit, with the tag of that commit in a comment (`rev: <commit SHA>  # frozen: <tag>`).
The pin covers the hook repository only: when prek sets up a hook, the hook's Python dependencies still come from PyPI at their newest versions.
prek has its own implementations of the `trailing-whitespace` and `check-yaml` hooks and runs those in place of the code in the hook repository, so these two hooks change with the prek version.

Dependabot updates the hooks each month, and changes the commit and the comment together.
Every Dependabot version update in `.github/dependabot.yml` (the actions, prek and the hooks) waits until a release is seven days old.
Security updates do not wait.

To update the hooks by hand, run:

```sh
prek autoupdate --freeze --cooldown-days 7 \
    --exclude-tag '*-{alpha,beta,rc}*' \
    --exclude-tag '*[0-9]{a,b,rc}[0-9]*' \
    --exclude-tag '*.dev[0-9]*'
```

Do not run a plain `prek autoupdate`.
Without `--freeze` it replaces the commits with tags, and without the `--exclude-tag` patterns it takes a pre-release, such as `v4.0.0-alpha.8`, `10.0.0b4` or `1.0.dev1`, when that is the newest tag of a hook repository.
`--cooldown-days 7` is the same seven-day wait that Dependabot applies.

### Testing

The `Test` workflow (`.github/workflows/test.yaml`) runs the action from the checkout against the package in `tests/sample-package`: the default mode with uploads disabled, the `build` mode, and the `publish` mode up to the upload, which is expected to fail there because the workflow has no trusted publisher.
A real upload to PyPI is not tested.

### Releasing

1. Check that the pinned versions are current.
   Dependabot updates the actions that `action.yaml` uses.
   The uv version (`DEFAULT_UV_VERSION` in `action.yaml`, also named in this README) is updated by hand.
2. Create the release using the GitHub Releases UI, with a new tag on `main` that is a [semantic version](https://semver.org) with a `v` prefix, of the form `vX.Y.Z` exactly.
   Choose the semantic version based on compatibility for users of this action. If backwards compatibility is broken, bump the major version.
3. The new tag starts the `Update Major Version Tag` workflow, which runs two jobs:
   - `verify` checks that the tag has the form `vX.Y.Z` and points to a commit on `main`;
   - `update-majorver` waits for approval in the `release` environment, then creates or moves the floating major version tag (i.e. `v3`) to the tagged commit.
4. Approve the `update-majorver` job from the workflow run page (**Review deployments**).
5. Update the pinned SHA in this README's examples to the new release.

Only a repository administrator can create a `vX.Y.Z` tag, so an administrator publishes the release.
Release tags are permanent: a tag ruleset blocks moving or deleting `vX.Y.Z` tags, and releases are immutable.
If a release is wrong, fix it in a new version.

We recommend that users pin the commit SHA of a release (see [Pinning the action](#pinning-the-action)).
The major version tags are kept for workflows that track them.

#### Release configuration

The `Update Major Version Tag` workflow runs no code from the repository and does not use the `GITHUB_TOKEN`.
The pieces it depends on are repository settings:

| Setting | Purpose |
| ------- | ------- |
| `release` environment | Required reviewer, no administrator bypass, deployments limited to `v*.*.*` tags. |
| Release GitHub App (`build-and-publish-to-pypi-release`) | Owned by the organization and installed on this repository only, with the single permission "Contents: Read and write". It is used only to push the floating `vX` tag. |
| `RELEASE_APP_CLIENT_ID` variable and `RELEASE_APP_PRIVATE_KEY` secret of the `release` environment | The App's client ID and private key. The key is readable only by a job running in the environment, so only after approval. The job exchanges it for a one-hour token limited to this repository. |
| Tag ruleset for `vX.Y.Z` | Blocks updating and deleting version tags. |
| Tag ruleset for creating `vX.Y.Z` | Restricts creating version tags to repository administrators. A tag starts the release workflow and is what Dependabot offers to users of the action, so no other credential with write access (the release App, a workflow's `GITHUB_TOKEN`) may add one. It is a separate ruleset so that its bypass does not extend to updating or deleting. |
| Tag ruleset for all other tags | Restricts creating any tag outside `v*` to repository administrators. Dependabot reads a bare version tag such as `1.9.9` as a release in the same series as `v1.0.0` and offers its commit to users that pin the action by SHA, so the credentials that cannot create a `v` tag must not be able to create one of these either. |
| Tag ruleset for the floating major tags | Restricts creating, updating and deleting `vX` tags to its bypass list, which should hold the release App only so that the `update-majorver` job is the one way to move them. The `GITHUB_TOKEN` is not on it. |

To set up the release App (an organization owner does this once):

1. Register a GitHub App owned by `lsst-sqre` named `build-and-publish-to-pypi-release`. Set the homepage URL to this repository, turn the webhook off, grant the repository permission "Contents: Read and write" and nothing else, and choose "Only on this account".
2. Install the App on `lsst-sqre` with only this repository selected.
3. Generate a private key for the App, then store the App's client ID and the key in the `release` environment:

   ```sh
   gh variable set RELEASE_APP_CLIENT_ID --repo lsst-sqre/build-and-publish-to-pypi --env release --body '<client ID>'
   gh secret set RELEASE_APP_PRIVATE_KEY --repo lsst-sqre/build-and-publish-to-pypi --env release < private-key.pem
   rm private-key.pem
   ```

4. Add the App to the bypass list of the "Major version tags" ruleset, and to no other ruleset.

To rotate the key, generate a new one in the App's settings, set the secret again and delete the old key there.
Do not use this App in another workflow or store its key anywhere else: whatever holds the key can move the major tag.
