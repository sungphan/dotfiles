"""Exercise the Unix installer without package installs or changing the real home."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'bin/install.sh'


class InstallerTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='nvim install ')
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.tools = self.home / 'mock-bin'
        self.tools.mkdir()
        # Only expose the utilities used by the fixture, so removing a mock
        # package manager cannot fall through to one installed on the host.
        for command in ('chmod', 'date', 'dirname', 'grep', 'mkdir', 'mktemp', 'mv', 'rm', 'rmdir', 'touch'):
            self.tools.joinpath(command).symlink_to(shutil.which(command))
        self.log = self.home / 'calls'
        self.env = dict(os.environ, HOME=str(self.home), SHELL='/bin/bash',
                        PATH=str(self.tools), XDG_CONFIG_HOME=str(self.home / 'config'),
                        XDG_DATA_HOME=str(self.home / 'data'), MOCK_ROOT=str(self.home),
                        MOCK_LOG=str(self.log), MOCK_OS='Darwin', MOCK_ARCH='arm64')
        self.stub('id', 'echo 1000')
        self.stub('uname', 'if [[ $1 == -s ]]; then echo "$MOCK_OS"; else echo "$MOCK_ARCH"; fi')
        self.stub('brew', '''if [[ $1 == --prefix ]]; then
    case "${2:-}" in
      node@24) echo "$MOCK_ROOT/node" ;;
      python@3.13) echo "$MOCK_ROOT/python" ;;
      openjdk@25) echo "$MOCK_ROOT/java" ;;
      *) echo "$MOCK_ROOT/brew" ;;
    esac
fi''')
        self.stub('git', '''if [[ $1 == clone ]]; then
    [[ ${MOCK_FAIL_CLONE:-0} == 0 ]] || exit 1
    mkdir -p "$3/bin" "$3/.git"
    echo '-- fixture' > "$3/bin/bootstrap.lua"
elif [[ $1 == -C ]]; then
    echo https://github.com/sung2708/nvim-config.git
fi''')
        self.stub('npm', 'if [[ $1 == install ]]; then mkdir -p "$3/node_modules/.bin"; fi')
        # install.sh prefers existing mise and uv; any download means the
        # fixture no longer matches the installer, so curl fails loudly.
        self.stub('curl', 'exit 1')
        self.stub('mise', '''case "$1" in
    bin-paths) shift; for tool in "$@"; do echo "$MOCK_ROOT/mise/${tool%@*}/bin"; done ;;
    where) echo "$MOCK_ROOT/mise/${2%@*}" ;;
esac''')
        self.stub('uv', '''if [[ $1 == python && $2 == find ]]; then
    echo "$MOCK_ROOT/uv-python/bin/python3"
fi''')
        for command in ('node', 'pnpm', 'python3'):
            self.stub(command, 'exit 0')
        self.stub('java', '''[[ $1 == -version ]] && echo 'openjdk version "25.0.0"' >&2
exit 0''')
        self.stub_nvim('[[ ${MOCK_FAIL_NVIM:-0} == 0 || ${*: -1} == --plugins ]]')
        self.stub('sudo', '"$@"')
        for command in ['apt-get', 'dnf', 'pacman']:
            self.stub(command, 'exit 0')

    def stub(self, name, body):
        path = self.tools / name
        path.write_text('#!/bin/bash\nprintf "%s %s\\n" "${0##*/}" "$*" >> "$MOCK_LOG"\n' + body + '\n')
        path.chmod(0o755)

    def stub_nvim(self, body):
        # install.sh probes the version before and after Homebrew; the stage
        # mocks below only decide the plugin and runtime bootstrap calls.
        self.stub('nvim', 'if [[ $* == *nvim-0.12* ]]; then exit "${MOCK_OLD_NVIM:-0}"; fi\n' + body)

    def install(self, **env):
        return subprocess.run(['/bin/bash', str(SCRIPT)], env=dict(self.env, **env),
                              capture_output=True, text=True)

    def test_backup_retry_and_shell_path(self):
        config = self.home / 'config/nvim'
        config.mkdir(parents=True)
        (config / 'init.lua').write_text('keep my config')
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        backups = list(config.parent.glob('nvim.backup-*'))
        self.assertEqual(len(backups), 1)
        self.assertEqual((backups[0] / 'init.lua').read_text(), 'keep my config')
        profile = (self.home / '.bashrc').read_text()
        subprocess.run(['/bin/bash', '-n'], input=profile, text=True, check=True)
        self.assertIn('/brew/bin/brew', profile)
        self.assertIn('shellenv', profile)
        self.assertEqual(self.install().returncode, 0)
        self.assertEqual((self.home / '.bashrc').read_text(), profile)
        self.assertEqual(len(list(config.parent.glob('nvim.backup-*'))), 1)
        self.assertEqual(self.log.read_text().count('git clone'), 1)
        calls = self.log.read_text()
        self.assertEqual(calls.count('nvim-0.12'), 4)
        self.assertEqual(calls.count('bin/bootstrap.lua --plugins'), 2)
        self.assertEqual(calls.count('nvim --headless -u NONE -i NONE -l'), 4)

    def test_failed_clone_preserves_config(self):
        config = self.home / 'config/nvim'
        config.mkdir(parents=True)
        (config / 'init.lua').write_text('unchanged')
        self.assertNotEqual(self.install(MOCK_FAIL_CLONE='1').returncode, 0)
        self.assertEqual((config / 'init.lua').read_text(), 'unchanged')
        self.assertFalse(list(config.parent.glob('nvim.backup-*')))
        self.assertFalse(list(config.parent.glob('nvim-install.*')))

    def test_second_installer_cannot_replace_active_plugins(self):
        data = self.home / 'data/nvim'
        (data / 'install.lock').mkdir(parents=True)
        (data / 'lazy').mkdir()
        (data / 'lazy/plugin').write_text('in use')
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Could not lock the install', result.stderr)
        self.assertEqual((data / 'lazy/plugin').read_text(), 'in use')
        self.assertTrue((data / 'install.lock').is_dir())
        self.assertFalse((self.home / 'config/nvim').exists())

    def test_first_runtime_failure_removes_active_config(self):
        config = self.home / 'config/nvim'
        result = self.install(MOCK_FAIL_NVIM='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(config.exists())
        failed = list(config.parent.glob('nvim.install-failed-*'))
        self.assertEqual(len(failed), 1)
        self.assertTrue((failed[0] / 'bin/bootstrap.lua').is_file())
        self.assertEqual(self.install().returncode, 0)

    def test_runtime_failure_restores_previous_config(self):
        config = self.home / 'config/nvim'
        config.mkdir(parents=True)
        (config / 'init.lua').write_text('previous config')
        plugins = self.home / 'data/nvim/lazy'
        plugins.mkdir(parents=True)
        (plugins / 'old-plugin').write_text('previous version')
        self.stub_nvim('''plugins="$XDG_DATA_HOME/nvim/lazy"
if [[ ${*: -1} == --plugins ]]; then
    mkdir -p "$plugins"
    touch "$plugins/new-plugin"
else
    test -f "$plugins/new-plugin" || exit 2
    test "${MOCK_FAIL_NVIM:-0}" = 0
fi''')
        result = self.install(MOCK_FAIL_NVIM='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((config / 'init.lua').read_text(), 'previous config')
        self.assertEqual((plugins / 'old-plugin').read_text(), 'previous version')
        self.assertFalse((plugins / 'new-plugin').exists())
        failed = list(config.parent.glob('nvim.install-failed-*'))
        self.assertEqual(len(failed), 1)
        self.assertTrue((failed[0] / 'bin/bootstrap.lua').is_file())
        self.assertEqual(self.install().returncode, 0)
        self.assertTrue((plugins / 'new-plugin').is_file())
        self.assertFalse((plugins / 'old-plugin').exists())
        self.assertEqual(len(list(plugins.parent.glob('lazy-backup.*/lazy/old-plugin'))), 1)

    def test_runtime_failure_restores_backup_when_new_config_is_gone(self):
        config = self.home / 'config/nvim'
        config.mkdir(parents=True)
        (config / 'init.lua').write_text('previous config')
        self.stub_nvim('''if [[ ${*: -1} != --plugins ]]; then
    mv "$XDG_CONFIG_HOME/nvim" "$XDG_CONFIG_HOME/moved-during-setup"
    exit 1
fi''')
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((config / 'init.lua').read_text(), 'previous config')
        self.assertTrue((config.parent / 'moved-during-setup/bin/bootstrap.lua').is_file())

    def test_old_neovim_stops_before_changes(self):
        result = self.install(MOCK_OLD_NVIM='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Neovim 0.12+ required', result.stderr)
        self.assertNotIn('git clone', self.log.read_text())
        self.assertFalse((self.home / 'config/nvim').exists())
        self.assertFalse((self.home / 'data/nvim').exists())

    def test_linux_dependencies_and_unsupported_platform(self):
        result = self.install(MOCK_OS='Linux', MOCK_ARCH='x86_64')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('apt-get install', self.log.read_text())
        for previous, manager in [('apt-get', 'dnf'), ('dnf', 'pacman')]:
            (self.tools / previous).unlink()
            result = self.install(MOCK_OS='Linux', MOCK_ARCH='aarch64')
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(manager + ' ', self.log.read_text())
        self.assertNotEqual(self.install(MOCK_OS='FreeBSD').returncode, 0)


if __name__ == '__main__':
    unittest.main()
