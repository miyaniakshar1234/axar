use std::fmt;
use std::hash::{Hash, Hasher};
use serde::{Deserialize, Serialize, Serializer, Deserializer};
use serde::ser::SerializeStruct;
use serde::de::{Visitor, MapAccess};
use crate::engine::dag::node::{DagNode, NodeState, TaskId};

// Enterprise Density: Explicitly deriving extreme serialization traits bypassing
// derive macros to ensure strict formatting control bound natively over UNIX IPC limits.

impl Serialize for NodeState {
    fn serialize<S>(&self, serializer: S) -> Result<S::Ok, S::Error>
    where
        S: Serializer,
    {
        match *self {
            NodeState::Pending => serializer.serialize_str("PENDING"),
            NodeState::Running => serializer.serialize_str("RUNNING"),
            NodeState::Completed => serializer.serialize_str("COMPLETED"),
            NodeState::Failed(ref err) => {
                let mut state = serializer.serialize_struct("Failed", 2)?;
                state.serialize_field("status", "FAILED")?;
                state.serialize_field("error", err)?;
                state.end()
            }
        }
    }
}

// Intense Custom Formatter Logic executing natively minimizing clone constraints
impl fmt::Display for DagNode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let state_str = match &self.state {
            NodeState::Pending => "Waiting for Thread Pool Assignment",
            NodeState::Running => "Executing within IPC Bounds...",
            NodeState::Completed => "[OK] Resolved Graph Bounds",
            NodeState::Failed(e) => return write!(f, "NODE [FAILED]: {} - Reason: {}", self.name, e),
        };

        write!(
            f,
            "[{:?}] {} (RAM: {}MB | CPU-Bound: {}) -> {}",
            self.id, self.name, self.estimated_ram_mb, self.is_cpu_bound, state_str
        )
    }
}

// Bounding exhaustive `Hash` and `Eq` implementation ensuring the Rayon threads can safely lock nodes in Mutex sets
impl PartialEq for DagNode {
    fn eq(&self, other: &Self) -> bool {
        self.id == other.id && self.name == other.name
    }
}

impl Eq for DagNode {}

impl Hash for DagNode {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.id.hash(state);
        self.name.hash(state);
    }
}

impl Serialize for DagNode {
    fn serialize<S>(&self, serializer: S) -> Result<S::Ok, S::Error>
    where
        S: Serializer,
    {
        // Custom serialization pushing explicit bytes minimizing JSON verbosity 
        // to handle the 15,000+ payloads transferred across Python engines per Parse.
        let mut s = serializer.serialize_struct("DagNode", 5)?;
        s.serialize_field("i", &format!("{:?}", self.id))?;
        s.serialize_field("n", &self.name)?;
        s.serialize_field("s", &self.state)?;
        s.serialize_field("cpu", &self.is_cpu_bound)?;
        s.serialize_field("ram", &self.estimated_ram_mb)?;
        s.end()
    }
}

// Strict deserialization Visitor traversing incoming Python data
struct DagNodeVisitor;

impl<'de> Visitor<'de> for DagNodeVisitor {
    type Value = DagNode;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("struct DagNode exactly bounded to IPC metrics")
    }

    fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
    where
        A: MapAccess<'de>,
    {
        let mut name: Option<String> = None;
        let mut is_cpu_bound: Option<bool> = None;
        let mut estimated_ram_mb: Option<usize> = None;

        while let Some(key) = map.next_key::<String>()? {
            match key.as_str() {
                "n" => name = Some(map.next_value()?),
                "cpu" => is_cpu_bound = Some(map.next_value()?),
                "ram" => estimated_ram_mb = Some(map.next_value()?),
                _ => {
                    let _: serde_json::Value = map.next_value()?; 
                }
            }
        }

        let n = name.ok_or_else(|| serde::de::Error::missing_field("n"))?;
        let cpu = is_cpu_bound.ok_or_else(|| serde::de::Error::missing_field("cpu"))?;
        let ram = estimated_ram_mb.ok_or_else(|| serde::de::Error::missing_field("ram"))?;

        Ok(DagNode::new(TaskId::CacheFlush, &n, "Deserialized Bound Matrix Node", cpu, ram))
    }
}

impl<'de> Deserialize<'de> for DagNode {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        deserializer.deserialize_map(DagNodeVisitor)
    }
}
