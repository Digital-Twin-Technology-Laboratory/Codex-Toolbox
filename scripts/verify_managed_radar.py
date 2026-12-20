#!/usr/bin/env python3
"""Verify cold start and three server adapters through one URL and one unchanged client binary.

Uses synthetic and projected aggregate fixtures and a temporary directory; never changes the
installed app, user settings, production feed, or local Radar cache.
"""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from threading import Thread

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--website-root', type=Path, default=Path(__file__).resolve().parents[1])
parser.add_argument('--client', type=Path, required=True)
args = parser.parse_args()
sys.path.insert(0, str(args.website_root))
from server import toolbox_four_task as four, toolbox_jobs as jobs, toolbox_radar_auto as auto
from server.test_toolbox_four_task import NOW as FOUR_NOW, samples, transport
from server.test_toolbox_feed import data as deep_swe_fixture
from server.toolbox_feed import Store, DEFAULT_CONFIG
from server.toolbox_public import Store as PublicStore, recommendations, editable_document, preview_manual
from server.test_toolbox_public import recommendation
from server.test_toolbox_feed import table, binding_and_scores, NOW

before = hashlib.sha256(args.client.read_bytes()).hexdigest()
with tempfile.TemporaryDirectory() as folder:
    cold = Path(folder) / 'cold'
    jobs.initialize(cold)
    store = Store(folder)
    store.sync(NOW, lambda url: (table(), {}), True)

    recommendation_store = PublicStore(folder, 'recommendations')
    recommendation_store.publish(recommendations(recommendation()), NOW)
    for feed in ('codex-rate-card', 'api-price-card'):
        PublicStore(folder, feed).seed([json.loads((args.website_root / 'server/toolbox-seeds' / (feed + '.json')).read_text())])

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            root = cold if self.path.startswith('/cold/') else Path(folder)
            raw = (root / 'public' / Path(self.path).name).read_bytes()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(raw)))
            self.end_headers(); self.wfile.write(raw)
        def log_message(self, *args):
            pass

    http = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    worker = Thread(target=http.serve_forever, daemon=True); worker.start()
    url = f'http://127.0.0.1:{http.server_port}/radar.json'
    def read():
        return subprocess.run([str(args.client), '--live-radar', '--radar-endpoint', url],
                              text=True, capture_output=True, check=True).stdout.strip()
    try:
        legacy = read()
        base = f'http://127.0.0.1:{http.server_port}/'
        def public_read(prefix=""):
            return subprocess.run([str(args.client), '--public-feeds-base', base + prefix], text=True, capture_output=True, check=True).stdout.strip()
        empty = public_read("cold/")
        assert 'models=0, recommendations=0,' in empty, empty
        public_before = public_read()
        binding, scores = binding_and_scores()
        config = {**DEFAULT_CONFIG, 'adapter': 'radar-bench'}
        candidate = store.preview(config, lambda url: (binding if url == config['bindingURL'] else scores[0], {}), NOW)
        store.activate(candidate['candidate'], NOW)
        modern = read()
        auto.enable(store)
        bench = store.state['document']
        def replay(key):
            if key == four.SOURCE:
                return four.collect(fetch=transport(samples()), now=FOUR_NOW)
            return bench if key == 'radar-bench' else deep_swe_fixture()
        auto.sync(folder, True, FOUR_NOW, collector=replay)
        assert 'scoreLabel=Radar Bench 分数' in read()
        auto.sync(folder, True, FOUR_NOW, collector=replay)
        weighted = read()
        assert 'scoreLabel=四题加权分数' in weighted and 'models=46,' in weighted, weighted
        updated = recommendations(recommendation())
        updated['recommendations'][0]['items'][0]['model'] = 'gpt-server-adapted'
        recommendation_store.publish(updated, NOW)
        for feed in ('codex-rate-card', 'api-price-card'):
            PublicStore(folder, feed).rollback(1)
        public_after = public_read()
        for feed in ('radar', 'recommendations', 'codex-rate-card', 'api-price-card'):
            current = Store(folder) if feed == 'radar' else PublicStore(folder, feed)
            draft = editable_document(feed, current.state)
            if feed == 'radar': draft['models'][0]['latest']['score'] = 81
            elif feed == 'recommendations': draft['recommendations'][0]['items'][0]['model'] = 'gpt-manually-maintained'
            elif feed == 'codex-rate-card': draft['version']['models'][0]['output_credits_per_million'] += 1
            else: draft['version']['models'][0]['standard']['output_usd_per_million'] += 1
            if feed in ('codex-rate-card', 'api-price-card'):
                # The preceding rollback may have the same wall-clock second.
                from datetime import timedelta
                from unittest.mock import patch
                from server import toolbox_feed as radar_module
                at = (radar_module.date(current.state['document']['versions'][-1]['effective_at']) + timedelta(seconds=1)).isoformat()
                with patch.object(radar_module, 'timestamp', return_value=at):
                    manual = preview_manual(current, feed, draft)
                    current.activate(manual['candidate'])
            else:
                manual = preview_manual(current, feed, draft)
                current.activate(manual['candidate'])
            assert current.state['paused']
        manual_radar = read()
        manual_public = public_read()
        assert 'costRows=1' in legacy and 'overallRows=1' in legacy, legacy
        assert 'scoreLabel=Radar Bench 分数' in modern and 'costRows=0' in modern and 'overallRows=0' in modern, modern
        assert hashlib.sha256(args.client.read_bytes()).hexdigest() == before
        print(json.dumps({'clientSHA256': before, 'sameBinary': True, 'sameURL': True,
                          'cold': empty, 'legacy': legacy, 'modern': modern, 'weighted': weighted, 'publicBefore': public_before, 'publicAfter': public_after, 'manualRadar': manual_radar, 'manualPublic': manual_public}, ensure_ascii=False, indent=2))
    finally:
        http.shutdown(); http.server_close(); worker.join()
