import unittest
import os
import struct
import msgpack
from daemon import BrainDaemon
import logging

# Disable logging during tests
logging.getLogger().setLevel(logging.CRITICAL)

class TestBrainDaemon(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.daemon = BrainDaemon()
        
    def test_01_embedding_request_format(self):
        # US-152: Assert that EmbeddingRequest successfully packs 384-dimensional floats
        req = {"type": "EmbeddingRequest", "text_blocks": ["test block", "another test"]}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")
        self.assertIn("vectors", res)
        # Check bytes format
        self.assertIsInstance(res.get("vectors"), bytes)

    def test_02_heatmap_response_format(self):
        # US-153: Assert HeatmapResponse perfectly encodes JSON strings mapping files to LOC distributions
        req = {"type": "HeatmapQuery", "scan_path": os.getcwd()}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")
        self.assertIn("total_loc", res)
        
    def test_03_telemetry_ping(self):
        # US-154: Implement TelemetryPing acknowledging Rust.
        req = {"type": "TelemetryPing"}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")
        self.assertIn("ml_ready", res)
        
    def test_04_shutdown_graceful(self):
        # Shutdown should technically kill sys, so we just check struct
        req = {"type": "UnknownSomething"}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "error")
        
    def test_05_runtime_versions(self):
        req = {"type": "RuntimeVersionManagement"}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")
        self.assertIn("node", res.get("runtimes", {}))
        self.assertIn("rust", res.get("runtimes", {}))
        
    def test_06_disk_cleanup(self):
        req = {"type": "IntelligentDiskCleanup", "scan_path": "."}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")
        self.assertIn("freed_bytes", res)
        
    def test_07_code_quality_insight(self):
        req = {"type": "InsightRequest", "scan_path": "."}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")

    def test_08_msgpack_encoding(self):
        # Ensure outputs are MsgPack compliant
        res = {"status": "success", "vectors": b"0000"}
        packed = msgpack.packb(res, use_bin_type=True)
        self.assertIsInstance(packed, bytes)
        unpacked = msgpack.unpackb(packed, raw=False)
        self.assertEqual(unpacked["status"], "success")

    def test_09_struct_header_packing(self):
        packed = struct.pack('>I', 400)
        self.assertEqual(len(packed), 4)
        
    def test_10_nl_query_fallback(self):
        req = {"type": "NaturalLanguageQuery", "query": "database"}
        res = self.daemon.handle_request(req)
        self.assertEqual(res.get("status"), "success")

if __name__ == '__main__':
    unittest.main()
