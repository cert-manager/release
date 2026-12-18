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

package shell

import (
	"context"
	"os"
	"os/exec"
)

// Runner runs a command. Command is the real implementation; tests can
// substitute a fake to record invocations without executing anything.
type Runner func(ctx context.Context, workDir string, cmd string, args ...string) error

// Command runs the given command with the given args
func Command(ctx context.Context, workDir string, cmd string, args ...string) error {
	c := exec.CommandContext(ctx, cmd, args...)

	// redirect all output
	// TODO: honour --debug flag
	c.Stdout = os.Stdout
	c.Stderr = os.Stderr

	c.Dir = workDir

	return c.Run()
}

// OutputRunner runs a command and returns what it wrote to stdout.
type OutputRunner func(ctx context.Context, workDir string, cmd string, args ...string) (string, error)

// Output runs a command and returns what it wrote to stdout. Stderr is
// redirected like in Command.
func Output(ctx context.Context, workDir string, cmd string, args ...string) (string, error) {
	c := exec.CommandContext(ctx, cmd, args...)
	c.Stderr = os.Stderr
	c.Dir = workDir
	out, err := c.Output()
	return string(out), err
}
