"""Collect public, tiered OpenAI prices. No account, API key or client build needed."""
from datetime import datetime, timezone
from decimal import Decimal
import hashlib
import http.client
import json
from pathlib import Path
import re
import sys
from urllib import request

DOC = 'https://developers.openai.com/api/docs/pricing'
URL = DOC + '.md'
MCP = 'https://developers.openai.com/mcp'
MODELS = ('gpt-6.3-astra', 'gpt-6.2-astra', 'gpt-6.2-sol', 'gpt-6.1-terra', 'gpt-6.1-sol',
          'gpt-6-astra', 'gpt-6-sol', 'gpt-6-luna', 'gpt-5.6-sol', 'gpt-5.6-terra',
          'gpt-5.6-luna', 'gpt-5.5 (<272K context length)')
UNIT = 'Prices per 1M tokens.'
TIER = 'Above 272,000 input tokens, Long rates apply to all input and output tokens in that request.'
HEADER = '| Model | ' + ' | '.join(size + ' context ' + column for size in ('Short', 'Long')
                                 for column in ('input', 'output', 'cached input', '30m write', '12h write')) + ' |'
SEPARATOR = '|' + ' --- |' * 11


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def read(url, message=None):
    req = request.Request(url, headers={'User-Agent': 'CodexToolbox-PublicPrices/1.0'})
    if message is not None:
        req.data = json.dumps(dict(jsonrpc='2.0', **message)).encode()
        req.add_header('Content-Type', 'application/json')
        req.add_header('Accept', 'application/json, text/event-stream')
    with request.build_opener(NoRedirect).open(req, timeout=25) as response:
        data = response.read(1024 * 1024 + 1)
        if len(data) > 1024 * 1024:
            raise ValueError('Unexpected document size')
        return data.decode('utf-8')


def rpc(message):
    body = read(MCP, message)
    if 'id' not in message:
        return
    if body.lstrip().startswith('{'):
        result = json.loads(body)
    else:
        frames = [json.loads(line[5:]) for line in body.splitlines() if line.startswith('data:')]
        result, = [frame for frame in frames if frame.get('id') == message['id']]
    if result.get('id') != message['id'] or 'error' in result or result['result'].get('isError'):
        raise ValueError('OpenAI Docs MCP error')
    return result['result']


def official_page():
    try:
        return read(URL), 'markdown'
    except (OSError, http.client.HTTPException) as exc:
        print('Pricing transport unavailable:', getattr(exc, 'code', type(exc).__name__))
    rpc({'id': 1, 'method': 'initialize', 'params': {
        'protocolVersion': '2025-06-18', 'capabilities': {},
        'clientInfo': {'name': 'CodexToolbox-PublicPrices', 'version': '1.0'}}})
    rpc({'method': 'notifications/initialized'})
    result = rpc({'id': 2, 'method': 'tools/call', 'params': {
        'name': 'fetch_openai_doc', 'arguments': {'url': DOC}}})
    item, = result['content']
    if item['type'] != 'text':
        raise ValueError('Unexpected document type')
    return item['text'], 'docs-mcp'


def select_prices(page):
    """Return only the reviewed price rows, never arbitrary documentation or error pages."""
    if UNIT not in page or TIER not in page:
        raise ValueError('Unknown pricing units or context threshold')
    lines = [line.strip() for line in page.splitlines() if line.strip()]
    out = [UNIT, TIER]
    for mode in ('Standard', 'Fast'):
        marker = '### ' + mode + ' pricing data'
        if lines.count(marker) != 1:
            raise ValueError('Missing or ambiguous price section')
        start = lines.index(marker) + 1
        if lines[start:start+2] != [HEADER, SEPARATOR]:
            raise ValueError('Unknown price columns')
        rows = {}
        for line in lines[start+2:]:
            if not line.startswith('|') or line.startswith('| Model |'):
                break
            model, *fields = [cell.strip() for cell in line.split('|')[1:-1]]
            if model not in MODELS:
                continue
            if model in rows or not line.endswith('|') or len(fields) != 10:
                raise ValueError('Invalid or duplicate model row')
            missing = set()
            if model == MODELS[-1]:
                missing = {3, 4, 8, 9} if mode == 'Standard' else set(range(3, 10))
            for i, value in enumerate(fields):
                if i in missing:
                    if value != '-':
                        raise ValueError('Unexpected price tier')
                elif not re.fullmatch(r'\$[0-9]{1,6}(?:\.[0-9]{1,10})?', value) or Decimal(value[1:]) <= 0:
                    raise ValueError('Invalid model price')
            for index in (0, 5):
                if index not in missing and Decimal(fields[index+2][1:]) > Decimal(fields[index][1:]):
                    raise ValueError('Invalid cache rate')
            rows[model] = '| ' + ' | '.join([model, *fields]) + ' |'
        if set(rows) != set(MODELS):
            raise ValueError('Incomplete model coverage')
        out.extend([marker, HEADER, SEPARATOR, *(rows[name] for name in MODELS), ''])
    return '\n'.join(out)


def collect():
    body, via = official_page()
    page = select_prices(body)
    stamp = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace('+00:00', 'Z')
    digest = hashlib.sha256((URL + '\n' + stamp + '\n' + page).encode()).hexdigest()
    return {'source': URL, 'checkedAt': stamp, 'page': page, 'sha256': digest, 'via': via}


if __name__ == '__main__':
    data = collect()
    Path(sys.argv[1]).write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
    print(data['checkedAt'], data['via'], len(MODELS), 'models, Standard + Fast')
