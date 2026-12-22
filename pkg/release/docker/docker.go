/*
Copyright 2021 The cert-manager Authors.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

package docker

import (
	"context"

	"github.com/cert-manager/release/pkg/shell"
)

// Load runs 'docker load' against the named .tar file
func Load(ctx context.Context, path string) error {
	return shell.Command(ctx, "", "docker", "load", "-i", path)
}

// Tag runs `docker tag` which tags the given image with a new tag
func Tag(ctx context.Context, image string, newTag string) error {
	return shell.Command(ctx, "", "docker", "tag", image, newTag)
}

// Push runs 'docker push' with the given image name. It returns what the
// command printed, which includes the digest of the pushed image.
func Push(ctx context.Context, image string) (string, error) {
	return shell.Output(ctx, "", "docker", "push", image)
}

// CreateManifestList creates a docker manifest list; see the `docker manifest create`
// command's `--help` for more information
func CreateManifestList(ctx context.Context, name string, imageNames []string) error {
	args := append([]string{"manifest", "create", name}, imageNames...)
	return shell.Command(ctx, "", "docker", args...)
}

// AnnotateManifestList annotates a docker manifest list; see the `docker manifest annotate`
// command's `--help` for more information
func AnnotateManifestList(ctx context.Context, manifestName, imageName, os, arch, variant string) error {
	return shell.Command(ctx, "",
		"docker", "manifest", "annotate", manifestName, imageName,
		"--os", os,
		"--arch", arch,
		"--variant", variant,
	)
}

// PushManifestList pushes a docker manifest list; see the `docker manifest push`
// command's `--help` for more information. It returns what the command
// printed, which includes the digest of the pushed manifest list.
func PushManifestList(ctx context.Context, name string) (string, error) {
	return shell.Output(ctx, "", "docker", "manifest", "push", name)
}
