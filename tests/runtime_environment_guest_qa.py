"""Compare the maintenance parser to native systemd in a disposable release VM."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

assert os.geteuid() == 0
assert Path('/sys/class/dmi/id/sys_vendor').read_text().strip() == 'AirLinkReleaseQA'
sys.path.insert(0, '/opt/airlink')
from deployment.runtime_environment import parse_environment

source = r'''AIRLINK_ENV_QA_NAME=Shared stock
AIRLINK_ENV_QA_LITERAL=$(touch /tmp/airlink-env-should-not-execute); `id` $HOME
AIRLINK_ENV_QA_COMMENT=literal # text
AIRLINK_ENV_QA_QUOTES=unquoted"literal"
AIRLINK_ENV_QA_SINGLE=' spaces $HOME
second line '
AIRLINK_ENV_QA_DOUBLE="quote: \"value\" slash: \\ dollar: \$HOME other: \q"
AIRLINK_ENV_QA_CONTINUED=one\
two
AIRLINK_ENV_QA_ESCAPE=one\ two
AIRLINK_ENV_QA_EMPTY=
'''
with tempfile.TemporaryDirectory(prefix='airlink-env-qa-', dir='/run') as directory:
    config = Path(directory)/'settings.env'
    config.write_text(source)
    config.chmod(0o600)
    command = 'import os,json; print(json.dumps({k:v for k,v in os.environ.items() if k.startswith("AIRLINK_ENV_QA_")}))'
    result = subprocess.run(['systemd-run','--quiet','--wait','--pipe','--collect',
        '--property=User=airlink','--property=EnvironmentFile='+str(config),
        '/usr/bin/python3','-c',command],capture_output=True,text=True,check=True)
    assert json.loads(result.stdout) == parse_environment(source)
print('RELEASE_QA_NATIVE_ENVIRONMENT_PARSING_OK')
