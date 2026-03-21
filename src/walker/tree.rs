// ============================================================================
// AXAR Rust — Tree Walker & Visitor Pattern Engine
// From PRD.md: "Hierarchical data traversal for scanner and analysis"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;

// ============================================================================
// Tree Node
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum NodeValue {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    Text(String),
    List(Vec<NodeValue>),
    Map(HashMap<String, NodeValue>),
}

impl fmt::Display for NodeValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            NodeValue::Null => write!(f, "null"),
            NodeValue::Bool(b) => write!(f, "{}", b),
            NodeValue::Int(n) => write!(f, "{}", n),
            NodeValue::Float(n) => write!(f, "{:.4}", n),
            NodeValue::Text(s) => write!(f, "{}", s),
            NodeValue::List(items) => {
                let strs: Vec<String> = items.iter().map(|v| format!("{}", v)).collect();
                write!(f, "[{}]", strs.join(", "))
            }
            NodeValue::Map(map) => {
                let strs: Vec<String> = map.iter()
                    .map(|(k, v)| format!("{}: {}", k, v))
                    .collect();
                write!(f, "{{{}}}", strs.join(", "))
            }
        }
    }
}

impl NodeValue {
    pub fn as_text(&self) -> Option<&str> {
        if let NodeValue::Text(s) = self { Some(s) } else { None }
    }

    pub fn as_int(&self) -> Option<i64> {
        if let NodeValue::Int(n) = self { Some(*n) } else { None }
    }

    pub fn as_float(&self) -> Option<f64> {
        if let NodeValue::Float(n) = self { Some(*n) } else { None }
    }

    pub fn as_bool(&self) -> Option<bool> {
        if let NodeValue::Bool(b) = self { Some(*b) } else { None }
    }

    pub fn is_null(&self) -> bool {
        matches!(self, NodeValue::Null)
    }

    pub fn type_name(&self) -> &str {
        match self {
            NodeValue::Null => "null",
            NodeValue::Bool(_) => "bool",
            NodeValue::Int(_) => "int",
            NodeValue::Float(_) => "float",
            NodeValue::Text(_) => "text",
            NodeValue::List(_) => "list",
            NodeValue::Map(_) => "map",
        }
    }
}

// ============================================================================
// Tree Node
// ============================================================================

#[derive(Debug, Clone)]
pub struct TreeNode {
    pub id: usize,
    pub name: String,
    pub node_type: String,
    pub value: NodeValue,
    pub children: Vec<TreeNode>,
    pub metadata: HashMap<String, String>,
    pub depth: usize,
    pub parent_id: Option<usize>,
}

impl TreeNode {
    pub fn new(id: usize, name: &str, node_type: &str) -> Self {
        Self {
            id,
            name: name.to_string(),
            node_type: node_type.to_string(),
            value: NodeValue::Null,
            children: Vec::new(),
            metadata: HashMap::new(),
            depth: 0,
            parent_id: None,
        }
    }

    pub fn with_value(mut self, value: NodeValue) -> Self {
        self.value = value;
        self
    }

    pub fn with_meta(mut self, key: &str, value: &str) -> Self {
        self.metadata.insert(key.to_string(), value.to_string());
        self
    }

    pub fn add_child(&mut self, mut child: TreeNode) {
        child.depth = self.depth + 1;
        child.parent_id = Some(self.id);
        self.children.push(child);
    }

    pub fn child_count(&self) -> usize {
        self.children.len()
    }

    pub fn is_leaf(&self) -> bool {
        self.children.is_empty()
    }

    pub fn descendant_count(&self) -> usize {
        let mut count = self.children.len();
        for child in &self.children {
            count += child.descendant_count();
        }
        count
    }

    pub fn height(&self) -> usize {
        if self.children.is_empty() {
            return 0;
        }
        self.children.iter()
            .map(|c| c.height())
            .max()
            .unwrap_or(0) + 1
    }

    pub fn find_by_name(&self, name: &str) -> Option<&TreeNode> {
        if self.name == name {
            return Some(self);
        }
        for child in &self.children {
            if let Some(found) = child.find_by_name(name) {
                return Some(found);
            }
        }
        None
    }

    pub fn find_by_type(&self, node_type: &str) -> Vec<&TreeNode> {
        let mut results = Vec::new();
        if self.node_type == node_type {
            results.push(self);
        }
        for child in &self.children {
            results.extend(child.find_by_type(node_type));
        }
        results
    }

    pub fn leaves(&self) -> Vec<&TreeNode> {
        let mut result = Vec::new();
        if self.is_leaf() {
            result.push(self);
        } else {
            for child in &self.children {
                result.extend(child.leaves());
            }
        }
        result
    }

    pub fn path_to_root(&self) -> Vec<String> {
        let mut path = vec![self.name.clone()];
        // This returns just the current node's name since we don't have parent ref
        path
    }
}

// ============================================================================
// Traversal Order
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum TraversalOrder {
    PreOrder,
    PostOrder,
    BreadthFirst,
}

// ============================================================================
// Walker Stats
// ============================================================================

#[derive(Debug, Clone)]
pub struct WalkerStats {
    pub nodes_visited: usize,
    pub max_depth: usize,
    pub leaf_nodes: usize,
    pub branch_nodes: usize,
    pub types_seen: HashMap<String, usize>,
}

impl WalkerStats {
    pub fn new() -> Self {
        Self {
            nodes_visited: 0,
            max_depth: 0,
            leaf_nodes: 0,
            branch_nodes: 0,
            types_seen: HashMap::new(),
        }
    }

    pub fn record(&mut self, node: &TreeNode) {
        self.nodes_visited += 1;
        if node.depth > self.max_depth {
            self.max_depth = node.depth;
        }
        if node.is_leaf() {
            self.leaf_nodes += 1;
        } else {
            self.branch_nodes += 1;
        }
        *self.types_seen.entry(node.node_type.clone()).or_insert(0) += 1;
    }
}

// ============================================================================
// Tree Walker
// ============================================================================

pub struct TreeWalker {
    pub stats: WalkerStats,
    pub order: TraversalOrder,
    pub max_depth: Option<usize>,
    pub type_filter: Option<String>,
    pub collected: Vec<String>,
}

impl TreeWalker {
    pub fn new(order: TraversalOrder) -> Self {
        Self {
            stats: WalkerStats::new(),
            order,
            max_depth: None,
            type_filter: None,
            collected: Vec::new(),
        }
    }

    pub fn with_max_depth(mut self, depth: usize) -> Self {
        self.max_depth = Some(depth);
        self
    }

    pub fn with_type_filter(mut self, node_type: &str) -> Self {
        self.type_filter = Some(node_type.to_string());
        self
    }

    pub fn walk(&mut self, root: &TreeNode) {
        match self.order {
            TraversalOrder::PreOrder => self.walk_pre_order(root),
            TraversalOrder::PostOrder => self.walk_post_order(root),
            TraversalOrder::BreadthFirst => self.walk_breadth_first(root),
        }
    }

    fn walk_pre_order(&mut self, node: &TreeNode) {
        if let Some(max) = self.max_depth {
            if node.depth > max { return; }
        }
        self.visit(node);
        for child in &node.children {
            self.walk_pre_order(child);
        }
    }

    fn walk_post_order(&mut self, node: &TreeNode) {
        if let Some(max) = self.max_depth {
            if node.depth > max { return; }
        }
        for child in &node.children {
            self.walk_post_order(child);
        }
        self.visit(node);
    }

    fn walk_breadth_first(&mut self, root: &TreeNode) {
        let mut queue = std::collections::VecDeque::new();
        queue.push_back(root);

        while let Some(node) = queue.pop_front() {
            if let Some(max) = self.max_depth {
                if node.depth > max { continue; }
            }
            self.visit(node);
            for child in &node.children {
                queue.push_back(child);
            }
        }
    }

    fn visit(&mut self, node: &TreeNode) {
        if let Some(ref filter) = self.type_filter {
            if node.node_type != *filter { return; }
        }
        self.stats.record(node);
        self.collected.push(node.name.clone());
    }

    pub fn reset(&mut self) {
        self.stats = WalkerStats::new();
        self.collected.clear();
    }
}

// ============================================================================
// Tree Builder
// ============================================================================

pub struct TreeBuilder {
    next_id: usize,
}

impl TreeBuilder {
    pub fn new() -> Self {
        Self { next_id: 0 }
    }

    pub fn node(&mut self, name: &str, node_type: &str) -> TreeNode {
        let id = self.next_id;
        self.next_id += 1;
        TreeNode::new(id, name, node_type)
    }

    pub fn leaf(&mut self, name: &str, value: NodeValue) -> TreeNode {
        self.node(name, "leaf").with_value(value)
    }

    pub fn branch(&mut self, name: &str, children: Vec<TreeNode>) -> TreeNode {
        let mut node = self.node(name, "branch");
        for child in children {
            node.add_child(child);
        }
        node
    }
}

// ============================================================================
// Report
// ============================================================================

pub fn format_walker_report(walker: &TreeWalker) -> String {
    let stats = &walker.stats;
    let mut lines = Vec::new();
    lines.push("═".repeat(50));
    lines.push("       AXAR TREE WALKER REPORT".to_string());
    lines.push("═".repeat(50));
    lines.push(format!("  Traversal:  {:?}", walker.order));
    lines.push(format!("  Visited:    {}", stats.nodes_visited));
    lines.push(format!("  Max Depth:  {}", stats.max_depth));
    lines.push(format!("  Leaves:     {}", stats.leaf_nodes));
    lines.push(format!("  Branches:   {}", stats.branch_nodes));
    lines.push(String::new());

    lines.push("  Types:".to_string());
    for (t, count) in &stats.types_seen {
        lines.push(format!("    {} = {}", t, count));
    }

    lines.push("═".repeat(50));
    lines.join("\n")
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_node_value() {
        let v = NodeValue::Text("hello".to_string());
        assert_eq!(v.as_text(), Some("hello"));
        assert_eq!(v.type_name(), "text");
        assert!(!v.is_null());

        let n = NodeValue::Int(42);
        assert_eq!(n.as_int(), Some(42));

        let null = NodeValue::Null;
        assert!(null.is_null());
    }

    #[test]
    fn test_tree_node() {
        let mut root = TreeNode::new(0, "root", "dir");
        let child = TreeNode::new(1, "child", "file");
        root.add_child(child);

        assert_eq!(root.child_count(), 1);
        assert!(!root.is_leaf());
        assert_eq!(root.height(), 1);
        assert_eq!(root.descendant_count(), 1);
    }

    #[test]
    fn test_find_operations() {
        let mut root = TreeNode::new(0, "root", "dir");
        let mut child1 = TreeNode::new(1, "src", "dir");
        let leaf = TreeNode::new(2, "main.rs", "file");
        child1.add_child(leaf);
        root.add_child(child1);

        assert!(root.find_by_name("main.rs").is_some());
        assert!(root.find_by_name("missing").is_none());

        let files = root.find_by_type("file");
        assert_eq!(files.len(), 1);

        let leaves = root.leaves();
        assert_eq!(leaves.len(), 1);
    }

    #[test]
    fn test_pre_order_walk() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("A", "node");
        let mut b = builder.node("B", "node");
        b.add_child(builder.leaf("D", NodeValue::Int(4)));
        b.add_child(builder.leaf("E", NodeValue::Int(5)));
        root.add_child(b);
        root.add_child(builder.leaf("C", NodeValue::Int(3)));

        let mut walker = TreeWalker::new(TraversalOrder::PreOrder);
        walker.walk(&root);

        assert_eq!(walker.collected, vec!["A", "B", "D", "E", "C"]);
        assert_eq!(walker.stats.nodes_visited, 5);
    }

    #[test]
    fn test_post_order_walk() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("A", "node");
        let mut b = builder.node("B", "node");
        b.add_child(builder.leaf("D", NodeValue::Int(4)));
        root.add_child(b);
        root.add_child(builder.leaf("C", NodeValue::Int(3)));

        let mut walker = TreeWalker::new(TraversalOrder::PostOrder);
        walker.walk(&root);

        assert_eq!(walker.collected, vec!["D", "B", "C", "A"]);
    }

    #[test]
    fn test_bfs_walk() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("A", "node");
        let mut b = builder.node("B", "node");
        b.add_child(builder.leaf("D", NodeValue::Int(4)));
        root.add_child(b);
        root.add_child(builder.leaf("C", NodeValue::Int(3)));

        let mut walker = TreeWalker::new(TraversalOrder::BreadthFirst);
        walker.walk(&root);

        assert_eq!(walker.collected, vec!["A", "B", "C", "D"]);
    }

    #[test]
    fn test_max_depth_filter() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("root", "node");
        let mut child = builder.node("child", "node");
        child.add_child(builder.leaf("grandchild", NodeValue::Null));
        root.add_child(child);

        let mut walker = TreeWalker::new(TraversalOrder::PreOrder)
            .with_max_depth(1);
        walker.walk(&root);

        assert_eq!(walker.stats.nodes_visited, 2); // root + child, not grandchild
    }

    #[test]
    fn test_type_filter() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("root", "dir");
        root.add_child(builder.node("src", "dir"));
        root.add_child(builder.leaf("main.rs", NodeValue::Null));

        let mut walker = TreeWalker::new(TraversalOrder::PreOrder)
            .with_type_filter("dir");
        walker.walk(&root);

        assert_eq!(walker.collected.len(), 2); // root + src
    }

    #[test]
    fn test_tree_builder() {
        let mut builder = TreeBuilder::new();
        let tree = builder.branch("root", vec![
            builder.leaf("a", NodeValue::Int(1)),
            builder.leaf("b", NodeValue::Int(2)),
        ]);

        assert_eq!(tree.child_count(), 2);
        assert_eq!(tree.children[0].name, "a");
    }

    #[test]
    fn test_walker_stats() {
        let mut builder = TreeBuilder::new();
        let mut root = builder.node("root", "dir");
        root.add_child(builder.leaf("file1", NodeValue::Null));
        root.add_child(builder.leaf("file2", NodeValue::Null));

        let mut walker = TreeWalker::new(TraversalOrder::PreOrder);
        walker.walk(&root);

        assert_eq!(walker.stats.branch_nodes, 1);
        assert_eq!(walker.stats.leaf_nodes, 2);
        assert_eq!(walker.stats.nodes_visited, 3);
    }

    #[test]
    fn test_report() {
        let mut builder = TreeBuilder::new();
        let root = builder.node("root", "test");

        let mut walker = TreeWalker::new(TraversalOrder::PreOrder);
        walker.walk(&root);

        let report = format_walker_report(&walker);
        assert!(report.contains("TREE WALKER"));
    }
}
