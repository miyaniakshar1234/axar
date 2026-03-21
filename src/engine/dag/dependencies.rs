use crate::engine::dag::node::{DagNode, TaskId};
use std::collections::{HashMap, HashSet};

/// Maps the absolute directed relationships validating that circular dependencies
/// cannot occur across the Titan Engine boundaries.
pub struct DependencyGraph {
    pub nodes: HashMap<TaskId, DagNode>,
    pub edges: HashMap<TaskId, Vec<TaskId>>,
    pub reverse_edges: HashMap<TaskId, Vec<TaskId>>,
}

impl DependencyGraph {
    pub fn new() -> Self {
        Self {
            nodes: HashMap::new(),
            edges: HashMap::new(),
            reverse_edges: HashMap::new(),
        }
    }

    pub fn add_node(&mut self, node: DagNode) {
        self.nodes.insert(node.id, node);
    }

    /// Explicitly declares that `src` must complete BEFORE `dest` begins.
    pub fn add_dependency(&mut self, src: TaskId, dest: TaskId) {
        self.edges.entry(src).or_default().push(dest);
        self.reverse_edges.entry(dest).or_default().push(src);
    }

    /// Topologically sorts the internal graph returning a valid execution layer sequence.
    /// This prevents thread deadlocks bounding exactly 25-30 threads per `Parallelengine.md`.
    pub fn resolve_topological_layers(&self) -> Result<Vec<Vec<TaskId>>, String> {
        let mut in_degree: HashMap<TaskId, usize> = HashMap::new();
        for &id in self.nodes.keys() {
            in_degree.insert(id, self.reverse_edges.get(&id).map_or(0, |v| v.len()));
        }

        let mut current_layer: Vec<TaskId> = in_degree.iter()
            .filter(|&(_, &count)| count == 0)
            .map(|(&id, _)| id)
            .collect();

        let mut layers = Vec::new();
        let mut processed = HashSet::new();

        while !current_layer.is_empty() {
            layers.push(current_layer.clone());
            for id in &current_layer {
                processed.insert(*id);
            }

            let mut next_layer = Vec::new();
            for &id in &current_layer {
                if let Some(children) = self.edges.get(&id) {
                    for &child in children {
                        if let Some(count) = in_degree.get_mut(&child) {
                            *count -= 1;
                            if *count == 0 {
                                next_layer.push(child);
                            }
                        }
                    }
                }
            }
            current_layer = next_layer;
        }

        if processed.len() != self.nodes.len() {
            return Err("Cyclic dependency detected! DAG resolution failed structurally.".to_string());
        }

        Ok(layers)
    }
}
