use std::collections::{HashMap, HashSet};

pub trait Task: Send + Sync {
    fn id(&self) -> &'static str;
    fn execute(&self) -> Result<(), String>;
    fn dependencies(&self) -> Vec<&'static str> {
        vec![]
    }
    // Determines if it requires dedicated IO thread vs CPU thread
    fn estimated_cost(&self) -> usize {
        1 
    }
}

pub struct DagEngine {
    tasks: HashMap<&'static str, Box<dyn Task>>,
}

impl DagEngine {
    pub fn new() -> Self {
        Self {
            tasks: HashMap::new(),
        }
    }

    pub fn register(&mut self, task: Box<dyn Task>) {
        self.tasks.insert(task.id(), task);
    }

    /// Performs a topological sort to resolve task execution order
    pub fn resolve_order(&self) -> Result<Vec<Vec<&'static str>>, String> {
        let mut in_degree: HashMap<&str, usize> = HashMap::new();
        let mut graph: HashMap<&str, Vec<&str>> = HashMap::new();

        // Initialize structures
        for &id in self.tasks.keys() {
            in_degree.insert(id, 0);
            graph.insert(id, Vec::new());
        }

        // Build Graph
        for (id, task) in &self.tasks {
            for dep in task.dependencies() {
                if !self.tasks.contains_key(dep) {
                    return Err(format!("Task {} has unknown dependency {}", id, dep));
                }
                graph.get_mut(dep).unwrap().push(id);
                *in_degree.get_mut(id).unwrap() += 1;
            }
        }

        let mut queue: Vec<&str> = in_degree.iter()
            .filter(|&(_, &deg)| deg == 0)
            .map(|(&id, _)| id)
            .collect();

        let mut sorted_layers = Vec::new();

        while !queue.is_empty() {
            let mut next_queue = Vec::new();
            sorted_layers.push(queue.clone());

            for node in queue {
                for &neighbor in &graph[node] {
                    let deg = in_degree.get_mut(neighbor).unwrap();
                    *deg -= 1;
                    if *deg == 0 {
                        next_queue.push(neighbor);
                    }
                }
            }
            queue = next_queue;
        }

        // Detect Cycles
        if sorted_layers.iter().map(|layer| layer.len()).sum::<usize>() < self.tasks.len() {
            return Err("Cyclic dependency detected in execution graph".to_string());
        }

        Ok(sorted_layers)
    }

    pub fn run_all(&self) -> Result<(), String> {
        let layers = self.resolve_order()?;
        
        for layer in layers {
            // Future: Execute this layer concurrently via Rayon
            for task_id in layer {
                if let Some(task) = self.tasks.get(task_id) {
                    task.execute()?;
                }
            }
        }
        Ok(())
    }
}
