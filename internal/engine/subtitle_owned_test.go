package engine

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/itskenny0/titanic-godot/internal/df"
)

// Every line in the owned game with words behind a studio cue is subtitled,
// and no cue reaches the screen.
func TestOwnedSubtitlesHaveNoStudioCues(t *testing.T) {
	root := os.Getenv("TAOOT_GAME_DATA")
	if root == "" {
		t.Skip("needs owned game files")
	}
	cue := regexp.MustCompile(`(?i)\.mov|^\W*vo\b|^\*|voice over`)
	recovered := map[string]string{}
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.EqualFold(filepath.Ext(path), ".pup") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		pup, err := df.ReadPuppet(data)
		if err != nil {
			return err
		}
		for _, key := range pup.DialogueOrder {
			line := pup.Dialogue[key]
			text := SubtitleText(line)
			if cue.MatchString(text) {
				t.Errorf("%s shows its cue: %q", key, text)
			}
			if text == "" && strings.Contains(strings.ToLower(line.Raw), ".mov") {
				t.Errorf("%s lost its words: %q", key, line.Raw)
			}
			if text != "" && strings.HasPrefix(line.Raw, "*") {
				recovered[key] = text
				if n := len(puppetSubtitleLines(text, func(s string) float64 { return float64(len(s)) * 6 })); n > 2 {
					t.Logf("%s wraps to %d lines", key, n)
				}
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for key, want := range map[string]string{
		"cash01.45":  "They're friends with Captain Smith. Smith! So handsome! So dashing!",
		"penny1.079": "They say he smuggles art. And he's not above selling stolen merchandise.",
	} {
		if recovered[key] != want {
			t.Errorf("%s: %q", key, recovered[key])
		}
	}
	t.Logf("%d lines recovered", len(recovered))
}
