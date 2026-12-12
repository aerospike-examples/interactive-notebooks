#
# Aerospike Interactive Notebooks Dockerfile (Database 8.2.1.0 / Tools 14.0.0 / Connect for Spark 6.1.0 / Spark 4.1)
#
# http://github.com/aerospike-examples/interactive-notebooks
#
# Provides Java, Python and Spark (Scala/PySpark) environments with a local Aerospike Enterprise DB.
#
# Changes from the 7.2.0.4 image:
#   * Base image: jupyter/base-notebook:python-3.8.6 (Ubuntu 20.04) -> quay.io/jupyter/base-notebook (Ubuntu 24.04).
#     Aerospike 8.2 and Tools 13.0.2+ no longer ship Ubuntu 20.04 packages.
#   * Server tarball: ubuntu20.04 -> ubuntu24.04; host www.aerospike.com -> download.aerospike.com.
#   * Debs installed with apt-get (resolves dependencies) instead of dpkg -i.
#   * Optional standalone Tools .deb if the server tarball does not bundle the wanted Tools version.
#   * Java 11 (Azul zulu-11 via deprecated apt-key) -> OpenJDK 17 from Ubuntu (Spark 4.1 requires Java 17).
#   * Spark 3.4.0 (scala 2.13) -> Spark 4.1.x; Aerospike Connect for Spark 4.5.1 -> 6.1.0 (spark4.1, scala 2.13).
#   * pip "sklearn" (permanently broken package name) -> "scikit-learn".
#   * Removed apt "python" package (does not exist on Ubuntu 22.04+); conda python from the base image is used.
#   * Removed jupyter_contrib_nbextensions (incompatible with Notebook 7; TOC is built into Notebook 7).
#   * Spark connector jar renamed upstream: aerospike-spark_2.13-<ver>-spark4.1-scala2.13-1-clientunshaded.jar.
#   * features.conf replaced with the eval key from citrusleaf/aerospike-server-enterprise etc/eval_features.conf.
#   * Loader download URL moved to aerospike-community org.
#   * Explicit CMD: newer docker-stacks images default to start-notebook.py, which would bypass our entrypoint.
#   * echo -e -> printf (RUN uses /bin/sh = dash, where echo -e prints a literal "-e").

# Must be Ubuntu 24.04 (noble) based.
ARG BASE_IMAGE=quay.io/jupyter/base-notebook:ubuntu-24.04
FROM ${BASE_IMAGE}

USER root

ENV AEROSPIKE_VERSION 8.2.1.0
ENV AEROSPIKE_SHA256 9a7afece4853b10e0dacddddde725584c65cc2ef254c2440829fbd09b4997cb7
ENV LOGFILE /var/log/aerospike/aerospike.log
ARG AEROSPIKE_TOOLS_VERSION=14.0.0
ARG AEROSPIKE_DISTRO=ubuntu24.04

# Leave empty if the server tarball already bundles the Tools version you want.
# Otherwise set to the standalone Tools version (e.g. 14.0.0); the .deb is fetched from
# https://download.aerospike.com/artifacts/aerospike-tools/<ver>/ (verify the exact file name there).
ARG AEROSPIKE_TOOLS_STANDALONE=
ARG AEROSPIKE_TOOLS_DEB=aerospike-tools_${AEROSPIKE_TOOLS_STANDALONE}_${AEROSPIKE_DISTRO}_x86_64.deb

ARG SPARK_VERSION=4.1.3
ARG AEROSPIKE_SPARK_VERSION=6.1.0
ARG AEROSPIKE_SPARK_JAR=aerospike-spark_2.13-${AEROSPIKE_SPARK_VERSION}-spark4.1-scala2.13-1-clientunshaded.jar

ARG AEROSPIKE_LOADER_VERSION=4.0.3

ARG NB_USER=jovyan
ARG NB_UID=1000
ENV USER ${NB_USER}
ENV NB_UID ${NB_UID}
ENV HOME /home/${NB_USER}
ENV JAVA_HOME /usr/lib/jvm/java-17-openjdk-amd64

RUN chown -R ${NB_UID} ${HOME}

# OS packages: Java 17 for Spark 4.1 / IJava, init-script helpers for /etc/init.d/aerospike, envsubst, pgrep.
RUN apt-get update -y \
  && apt-get install -y --no-install-recommends \
       openjdk-17-jdk-headless wget curl unzip ca-certificates \
       gettext-base procps sysvinit-utils init-system-helpers \
  && rm -rf /var/lib/apt/lists/*

# spark notebook
RUN mkdir /opt/spark-nb; cd /opt/spark-nb \
  && wget -qO- "https://archive.apache.org/dist/spark/spark-${SPARK_VERSION}/spark-${SPARK_VERSION}-bin-hadoop3.tgz" | tar -xz \
  && ln -s spark-${SPARK_VERSION}-bin-hadoop3 spark-dir-link \
  && pip install --no-cache-dir findspark numpy pandas matplotlib scikit-learn \
  && wget -q "https://download.aerospike.com/artifacts/aerospike-spark/${AEROSPIKE_SPARK_VERSION}/${AEROSPIKE_SPARK_JAR}" \
  && ln -s ${AEROSPIKE_SPARK_JAR} aerospike-jar-link

# Aerospike server + tools, loader, Python/Mongo clients, IJava kernel
RUN mkdir -p /var/run/aerospike /tmp/as && cd /tmp/as \
  && wget -q "https://download.aerospike.com/artifacts/aerospike-server-enterprise/${AEROSPIKE_VERSION}/aerospike-server-enterprise_${AEROSPIKE_VERSION}_tools-${AEROSPIKE_TOOLS_VERSION}_${AEROSPIKE_DISTRO}_x86_64.tgz" -O aerospike-server.tgz \
  && echo "$AEROSPIKE_SHA256 *aerospike-server.tgz" | sha256sum -c - \
  && mkdir aerospike \
  && tar xzf aerospike-server.tgz --strip-components=1 -C aerospike \
  && apt-get update -y \
  && apt-get install -y --no-install-recommends $(find /tmp/as/aerospike -name 'aerospike-server*.deb') \
  && if [ -n "${AEROSPIKE_TOOLS_STANDALONE}" ]; then \
       wget -q "https://download.aerospike.com/artifacts/aerospike-tools/${AEROSPIKE_TOOLS_STANDALONE}/${AEROSPIKE_TOOLS_DEB}" -O /tmp/as/aerospike-tools.deb \
       && apt-get install -y --no-install-recommends /tmp/as/aerospike-tools.deb ; \
     else \
       apt-get install -y --no-install-recommends $(find /tmp/as/aerospike -name 'aerospike-tools*.deb') ; \
     fi \
  && mkdir -p /opt/aerospike/lib/java \
  && wget -q "https://github.com/aerospike-community/aerospike-loader/releases/download/${AEROSPIKE_LOADER_VERSION}/aerospike-load-${AEROSPIKE_LOADER_VERSION}-jar-with-dependencies.jar" \
       -O /opt/aerospike/lib/java/aerospike-load-${AEROSPIKE_LOADER_VERSION}-jar-with-dependencies.jar \
  && pip install --no-cache-dir aerospike pymongo \
  && wget -q "https://github.com/SpencerPark/IJava/releases/download/v1.3.0/ijava-1.3.0.zip" -O ijava-kernel.zip \
  && unzip -q ijava-kernel.zip -d ijava-kernel \
  && python ijava-kernel/install.py --sys-prefix \
  && cd / && rm -rf /tmp/as /var/lib/apt/lists/* \
  && apt-get autoremove -y \
  && mkdir -p /var/log/aerospike

COPY aerospike /etc/init.d/
RUN chmod 755 /etc/init.d/aerospike && usermod -a -G aerospike ${NB_USER}

# Add the Aerospike configuration specific to this dockerfile
COPY aerospike.template.conf /etc/aerospike/aerospike.template.conf
COPY aerospike.conf /etc/aerospike/aerospike.conf
# features.conf: eval key, valid-until-version 8.9, single node (old key was 7.2-only).
COPY features.conf /etc/aerospike/features.conf

RUN chown -R ${NB_UID} /etc/aerospike /opt/aerospike /var/log/aerospike /var/run/aerospike

COPY notebooks* /home/${NB_USER}/notebooks
RUN echo "Versions:" > /home/${NB_USER}/notebooks/README.md \
  && python -V >> /home/${NB_USER}/notebooks/README.md \
  && java -version 2>> /home/${NB_USER}/notebooks/README.md \
  && asd --version >> /home/${NB_USER}/notebooks/README.md \
  && printf 'Aerospike Python Client %s\n' "$(pip show aerospike | sed -n 's/^Version: //p')" >> /home/${NB_USER}/notebooks/README.md \
  && printf 'Aerospike Connect for Spark %s (Spark %s)\n' "${AEROSPIKE_SPARK_VERSION}" "${SPARK_VERSION}" >> /home/${NB_USER}/notebooks/README.md

COPY jupyter_notebook_config.py /home/${NB_USER}/
RUN fix-permissions /home/${NB_USER}/

# entrypoint.sh replaces start-notebook.sh; CMD must point at it explicitly because
# current docker-stacks images default to CMD ["start-notebook.py"].
COPY entrypoint.sh /usr/local/bin/start-notebook.sh
RUN chmod 755 /usr/local/bin/start-notebook.sh
WORKDIR /home/${NB_USER}/notebooks
USER ${NB_USER}
CMD ["start-notebook.sh"]
