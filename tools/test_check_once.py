import unittest

from check_once import tree_key


class TreeKeyTest(unittest.TestCase):
    def test_any_change_changes_the_key(self):
        base = tree_key(b"abc", b"", b"")
        self.assertEqual(base, tree_key(b"abc", b"", b""))
        self.assertNotEqual(base, tree_key(b"abd", b"", b""))
        self.assertNotEqual(base, tree_key(b"abc", b"diff", b""))
        self.assertNotEqual(base, tree_key(b"abc", b"", b"new.txt"))

    def test_parts_cannot_be_shifted_into_each_other(self):
        self.assertNotEqual(tree_key(b"ab", b"c", b""), tree_key(b"a", b"bc", b""))


if __name__ == "__main__":
    unittest.main()
