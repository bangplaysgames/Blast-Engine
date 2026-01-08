#version 450

// Uniform buffer with matrices (std140 layout)
layout(binding = 0, std140) uniform UniformBufferObject {
    mat4 proj;
    mat4 view;
    mat4 model;
} ubo;

// Vertex inputs
layout(location = 0) in vec3 inPosition;
layout(location = 1) in vec3 inColor;

// Output to fragment shader
layout(location = 0) out vec3 fragColor;

void main() {
    gl_Position = ubo.proj * ubo.view * ubo.model * vec4(inPosition, 1.0);
    fragColor = inColor;
}
