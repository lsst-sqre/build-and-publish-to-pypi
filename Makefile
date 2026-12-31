# Installs prek, at the version that the Lint workflow uses, and the git hook
# that runs the hooks in .pre-commit-config.yaml at each commit.
.PHONY: init
init:
	pip install --upgrade pip
	pip install -r .github/requirements/prek.txt
	prek install
