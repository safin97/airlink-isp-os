"""EnvironmentFile values must survive maintenance without shell execution."""
import json
import os
from pathlib import Path
import subprocess
import sys
import pytest
from deployment import runtime_environment as runtime


@pytest.mark.parametrize('source, expected', [
    ('AIRLINK_FIB_CARD_MANAGER_NAME=Shared stock\n', {'AIRLINK_FIB_CARD_MANAGER_NAME': 'Shared stock'}),
    (' A = first  second \t\r\nA=last value\nEMPTY=\n', {'A':'last value','EMPTY':''}),
    ('# comment\n; comment\nignored\nA=literal # value\n', {'A':'literal # value'}),
    ('A=" quoted value "\nB=\'two\nlines\'\n', {'A':' quoted value ','B':'two\nlines'}),
    ('A=one\\\ntwo\nB="one\\\ntwo"\n', {'A':'onetwo','B':'onetwo'}),
    ('A=one\\ two\nB="one\\q \\$HOME \\"quote\\""\n', {'A':'one two','B':'one\\q $HOME "quote"'}),
    ('A=unquoted"literal"\nB=\'\\literal $HOME\'\n', {'A':'unquoted"literal"','B':'\\literal $HOME'}),
    ('A=$(command); `command` $HOME\n', {'A':'$(command); `command` $HOME'}),
    ('A=کوردی AirLink\n', {'A':'کوردی AirLink'}),
])
def test_systemd_environment_values(source, expected):
    assert runtime.parse_environment(source) == expected


@pytest.mark.parametrize('source', ['BAD-NAME=secret', 'A="secret', 'A=\x00secret', 'A=\ufeffsecret', 'A="secret" unexpected'])
def test_invalid_environment_never_exposes_values(source):
    with pytest.raises(ValueError) as error:
        runtime.parse_environment(source)
    assert 'secret' not in str(error.value)


def test_migration_execution_keeps_values_literal_and_preserves_exit_status(tmp_path):
    root=tmp_path/'runtime';bin_dir=root/'venv/bin';bin_dir.mkdir(parents=True)
    marker=tmp_path/'must-not-exist';result=tmp_path/'result.json'
    executable=bin_dir/'alembic'
    executable.write_text('#!/usr/bin/env python3\nimport os,json,sys\nfrom pathlib import Path\n'+
        'Path('+repr(str(result))+').write_text(json.dumps({"value":os.environ["AIRLINK_FIB_CARD_MANAGER_NAME"],"literal":os.environ["LITERAL"],"cwd":os.getcwd(),"args":sys.argv[1:]}))\nsys.exit(23)\n')
    executable.chmod(0o755)
    env_file=tmp_path/'airlink.env'
    literal='$(touch '+str(marker)+'); `touch '+str(marker)+'` $HOME'
    env_file.write_text('AIRLINK_FIB_CARD_MANAGER_NAME=Shared stock\nLITERAL='+literal+'\n')
    script='from pathlib import Path; from deployment import runtime_environment as r; r.ROOT=Path('+repr(str(root))+'); r.ENVIRONMENT=Path('+repr(str(env_file))+'); r.main()'
    completed=subprocess.run([sys.executable,'-c',script,'migrate'],cwd=Path(__file__).resolve().parents[1],capture_output=True,text=True)
    assert completed.returncode==23,completed.stderr
    assert not marker.exists()
    assert json.loads(result.read_text())=={'value':'Shared stock','literal':literal,'cwd':str(root),'args':['-c','database/alembic.ini','upgrade','head']}


def test_maintenance_scripts_do_not_source_environment():
    root=Path(__file__).resolve().parents[1]
    for name,operation in [('migrate.sh','migrate'),('invalidate-analytics.sh','invalidate-analytics')]:
        script=(root/'deployment'/name).read_text()
        assert 'source ' not in script and 'set -a' not in script
        assert 'runtime_environment.py '+operation in script
        assert '/usr/sbin/runuser -u airlink -- ' in script
