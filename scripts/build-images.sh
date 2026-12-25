#!/bin/sh
# Builds the server and web app images, <repo> and <repo>-web. With --push it
# also pushes them, tagged with the version given, to the GitHub Container
# Registry.
#   scripts/build-images.sh 1.2.0          build only
#   scripts/build-images.sh 1.2.0 --push   build and push
# A push also lists each image as NAME@sha256:DIGEST in pushed-images.txt,
# for the release job that signs their build provenance.
set -e
cd "$(dirname "$0")/.."

version="$1"
push_flag="$2"
registry="ghcr.io/kevin-the-llm"
# On GitHub the name comes from the repo. Elsewhere it is only a local tag.
repository_name="${GITHUB_REPOSITORY:-kevin-the-llm/kevin-app-local}"
app_name="${repository_name#*/}"

if [ -z "$version" ]; then
    echo "usage: $0 VERSION [--push]"
    exit 2
fi

# Adds the image just pushed, by its registry digest, to pushed-images.txt.
# printf is needed: a bare {{.Manifest.Digest}} makes buildx ignore --format.
record_digest() {
    digest=$(docker buildx imagetools inspect --format '{{printf "%s" .Manifest.Digest}}' "$1")
    echo "${1%:*}@$digest" >> pushed-images.txt
}

if [ "$push_flag" = "--push" ]; then
    # Emptied, not deleted: the release job reads it even with no image.
    : > pushed-images.txt
fi

build_image() {
    # $1 is the image name, $2 the Dockerfile, $3 the build context.
    if [ ! -f "$2" ]; then
        echo "No $2 yet: no $1 image."
        return 0
    fi
    image="$registry/$1:$version"
    echo "Building $image"
    # The source label links the package to this repo on GitHub.
    docker build --pull --tag "$image" --file "$2" \
        --label "org.opencontainers.image.source=https://github.com/kevin-the-llm/$app_name" \
        --label "org.opencontainers.image.licenses=Apache-2.0" \
        "$3"
    if [ "$push_flag" = "--push" ]; then
        docker push "$image"
        record_digest "$image"
    fi
}

build_image "$app_name" server/Dockerfile server
build_image "$app_name-web" web/Dockerfile .
